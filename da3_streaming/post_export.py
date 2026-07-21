"""Post-streaming export: GLB, depth_vis, and USD (point cloud + mesh).

Called automatically after da3_streaming.py finishes. Loads a sample of
per-frame NPZ outputs, reconstructs a DA3 Prediction object, and invokes
the standard DA3 exporters so the streaming mode produces the same rich
output as the two-pass standard mode.

USD export additionally requires: pip install usd-core
"""

from __future__ import annotations

import glob
import os
import sys

import numpy as np

# Ensure the DA3 package is importable when running from /app/da3_streaming
_SRC_PATH = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "src")
if _SRC_PATH not in sys.path:
    sys.path.insert(0, _SRC_PATH)


def _sample_indices(total: int, max_n: int) -> list[int]:
    """Return at most max_n evenly-spaced indices in [0, total)."""
    if total <= max_n:
        return list(range(total))
    step = total / max_n
    return sorted({int(i * step) for i in range(max_n)})


def _load_camera_poses(poses_path: str) -> np.ndarray | None:
    """Load C2W 4×4 matrices from camera_poses.txt (16 floats per line)."""
    if not os.path.exists(poses_path):
        return None
    poses = []
    with open(poses_path) as f:
        for line in f:
            vals = list(map(float, line.strip().split()))
            if len(vals) == 16:
                poses.append(np.array(vals, dtype=np.float64).reshape(4, 4))
    return np.stack(poses) if poses else None


def build_prediction_from_streaming_output(output_dir: str, max_frames: int = 50):
    """Reconstruct a DA3 Prediction from per-frame NPZ files.

    Evenly samples up to max_frames from results_output/frame_*.npz.
    Camera extrinsics are read from camera_poses.txt (C2W) and inverted
    to produce the W2C convention expected by the DA3 exporters.
    """
    from depth_anything_3.specs import Prediction

    npz_dir = os.path.join(output_dir, "results_output")
    # Sort by numeric frame index, not lexicographically
    npz_files = sorted(
        glob.glob(os.path.join(npz_dir, "frame_*.npz")),
        key=lambda p: int(os.path.splitext(os.path.basename(p))[0].split("_")[1]),
    )
    if not npz_files:
        raise FileNotFoundError(f"No frame_*.npz files found in {npz_dir}")

    total = len(npz_files)
    indices = _sample_indices(total, max_frames)

    depths, confs, images, intrinsics_list = [], [], [], []
    for idx in indices:
        data = np.load(npz_files[idx])
        depths.append(data["depth"].astype(np.float32))   # (H, W)
        confs.append(data["conf"].astype(np.float32))     # (H, W)
        images.append(data["image"])                       # (H, W, 3) uint8
        K = data["intrinsics"]
        intrinsics_list.append(K.reshape(3, 3).astype(np.float32))

    depth_arr = np.stack(depths)        # (N, H, W)
    conf_arr = np.stack(confs)          # (N, H, W)
    image_arr = np.stack(images)        # (N, H, W, 3)
    intrinsics_arr = np.stack(intrinsics_list)  # (N, 3, 3)

    # Load per-frame C2W poses and invert to W2C
    poses_path = os.path.join(output_dir, "camera_poses.txt")
    c2w_all = _load_camera_poses(poses_path)
    extrinsics_arr: np.ndarray | None = None
    if c2w_all is not None and len(c2w_all) >= total:
        c2w_sampled = c2w_all[indices]                                   # (N, 4, 4)
        extrinsics_arr = np.linalg.inv(c2w_sampled).astype(np.float32)  # W2C (N, 4, 4)

    return Prediction(
        depth=depth_arr,
        is_metric=0,
        conf=conf_arr,
        extrinsics=extrinsics_arr,
        intrinsics=intrinsics_arr,
        processed_images=image_arr,
        sky=None,
        gaussians=None,
        aux={},
    )


def run_post_export(
    output_dir: str,
    export_glb: bool = True,
    export_depth_vis: bool = True,
    export_usd: bool = True,
    max_frames: int = 50,
) -> None:
    """Generate GLB, depth_vis, and USD assets from streaming outputs."""
    print("\n[post_export] Starting post-streaming export…")

    # ── GLB + depth_vis ───────────────────────────────────────────────────────
    if export_glb or export_depth_vis:
        print(f"[post_export] Loading up to {max_frames} sampled frames from NPZ files…")
        try:
            prediction = build_prediction_from_streaming_output(output_dir, max_frames)
        except Exception as exc:
            print(f"[post_export] Warning: could not load NPZ frames: {exc}")
            prediction = None

        if prediction is not None:
            if export_glb and prediction.extrinsics is not None:
                print("[post_export] Exporting scene.glb…")
                try:
                    from depth_anything_3.utils.export.glb import export_to_glb

                    export_to_glb(prediction, output_dir, export_depth_vis=False)
                    print(f"[post_export]   → {os.path.join(output_dir, 'scene.glb')}")
                except Exception as exc:
                    print(f"[post_export] Warning: GLB export failed: {exc}")
            elif export_glb:
                print("[post_export] Skipping GLB: no camera extrinsics available.")

            if export_depth_vis:
                print("[post_export] Exporting depth_vis/…")
                try:
                    from depth_anything_3.utils.export.depth_vis import export_to_depth_vis

                    export_to_depth_vis(prediction, output_dir)
                    print(f"[post_export]   → {os.path.join(output_dir, 'depth_vis/')}")
                except Exception as exc:
                    print(f"[post_export] Warning: depth_vis export failed: {exc}")

    # ── USD ───────────────────────────────────────────────────────────────────
    if export_usd:
        ply_path = os.path.join(output_dir, "pcd", "combined_pcd.ply")
        poses_path = os.path.join(output_dir, "camera_poses.txt")
        intrinsic_path = os.path.join(output_dir, "intrinsic.txt")

        if not os.path.exists(ply_path):
            print(f"[post_export] Warning: {ply_path} not found, skipping USD export.")
        else:
            try:
                from depth_anything_3.utils.export.usd import (
                    export_to_usd_mesh,
                    export_to_usd_pointcloud,
                )

                print("[post_export] Exporting scene_pointcloud.usd…")
                export_to_usd_pointcloud(ply_path, output_dir, poses_path, intrinsic_path)
                print(f"[post_export]   → {os.path.join(output_dir, 'scene_pointcloud.usd')}")

                print("[post_export] Running Poisson reconstruction + exporting scene_mesh.usd…")
                export_to_usd_mesh(ply_path, output_dir, poses_path, intrinsic_path)
                print(f"[post_export]   → {os.path.join(output_dir, 'scene_mesh.usd')}")

            except ImportError as exc:
                print(f"[post_export] USD export skipped (missing dependency): {exc}")
                print("[post_export] Install with: pip install usd-core")
            except Exception as exc:
                print(f"[post_export] Warning: USD export failed: {exc}")

    print("[post_export] Done.")
