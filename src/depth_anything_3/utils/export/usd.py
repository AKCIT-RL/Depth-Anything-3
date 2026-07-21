from __future__ import annotations

import os
import numpy as np

try:
    from pxr import Gf, Sdf, Usd, UsdGeom, UsdPhysics, Vt

    _USD_AVAILABLE = True
except ImportError:
    _USD_AVAILABLE = False

try:
    import open3d as o3d

    _OPEN3D_AVAILABLE = True
except ImportError:
    _OPEN3D_AVAILABLE = False


def _require_usd():
    if not _USD_AVAILABLE:
        raise ImportError(
            "OpenUSD is required for USD export. Install with: pip install usd-core"
        )


def _require_open3d():
    if not _OPEN3D_AVAILABLE:
        raise ImportError("open3d is required for mesh reconstruction. pip install open3d")


def _load_camera_poses(poses_path: str) -> np.ndarray | None:
    """Load C2W 4×4 matrices from camera_poses.txt (16 floats per line)."""
    if not poses_path or not os.path.exists(poses_path):
        return None
    poses = []
    with open(poses_path) as f:
        for line in f:
            vals = list(map(float, line.strip().split()))
            if len(vals) == 16:
                poses.append(np.array(vals, dtype=np.float64).reshape(4, 4))
    return np.stack(poses) if poses else None


def _cv_to_usd_world() -> np.ndarray:
    """4×4: CV world (Z-fwd, Y-down) → USD/Omniverse world (Z-back, Y-up)."""
    T = np.eye(4, dtype=np.float64)
    T[1, 1] = -1.0
    T[2, 2] = -1.0
    return T


def _setup_stage(path: str) -> "Usd.Stage":
    stage = Usd.Stage.CreateNew(path)
    UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
    UsdGeom.SetStageMetersPerUnit(stage, 1.0)
    stage.DefinePrim("/World", "Xform")
    stage.SetDefaultPrim(stage.GetPrimAtPath("/World"))
    return stage


def _gf_matrix(m: np.ndarray) -> "Gf.Matrix4d":
    mat = Gf.Matrix4d()
    for r in range(4):
        mat.SetRow(r, Gf.Vec4d(float(m[r, 0]), float(m[r, 1]), float(m[r, 2]), float(m[r, 3])))
    return mat


def _add_cameras(stage: "Usd.Stage", c2w_poses: np.ndarray) -> None:
    """Add UsdGeom.Camera prims for each C2W pose, converted to USD world space."""
    T = _cv_to_usd_world()
    # USD cameras look down -Z; CV cameras look down +Z → flip local Y and Z
    flip_cam = np.eye(4, dtype=np.float64)
    flip_cam[1, 1] = -1.0
    flip_cam[2, 2] = -1.0

    UsdGeom.Xform.Define(stage, "/World/Cameras")
    for i, c2w in enumerate(c2w_poses):
        usd_c2w = T @ c2w @ flip_cam
        cam_prim = UsdGeom.Camera.Define(stage, f"/World/Cameras/cam_{i:04d}")
        xf = UsdGeom.Xformable(cam_prim)
        xf.AddTransformOp().Set(_gf_matrix(usd_c2w))


def _pts_to_vt(points: np.ndarray) -> "Vt.Vec3fArray":
    pts = points.astype(np.float32)
    return Vt.Vec3fArray([Gf.Vec3f(float(p[0]), float(p[1]), float(p[2])) for p in pts])


def _colors_to_vt(colors: np.ndarray) -> "Vt.Vec3fArray":
    cols = colors.astype(np.float32)
    return Vt.Vec3fArray([Gf.Vec3f(float(c[0]), float(c[1]), float(c[2])) for c in cols])


def export_to_usd_pointcloud(
    ply_path: str,
    export_dir: str,
    camera_poses_path: str | None = None,
    intrinsic_path: str | None = None,
) -> str:
    """Export streaming combined PLY to an Omniverse-compatible point cloud USD.

    Loads the merged PLY, converts to Y-up world space, and writes
    UsdGeom.Points with per-point RGB colour. Camera poses are added as
    UsdGeom.Camera prims when camera_poses.txt is present.

    Returns path to the written .usd file.
    """
    _require_usd()
    _require_open3d()

    pcd = o3d.io.read_point_cloud(ply_path)
    points = np.asarray(pcd.points, dtype=np.float64)
    colors = np.asarray(pcd.colors, dtype=np.float32)  # [0, 1]

    # CV world → USD world (Y-up)
    T = _cv_to_usd_world()
    pts_h = np.column_stack([points, np.ones(len(points))])
    points_usd = (T @ pts_h.T).T[:, :3].astype(np.float32)

    os.makedirs(export_dir, exist_ok=True)
    out_path = os.path.join(export_dir, "scene_pointcloud.usd")
    stage = _setup_stage(out_path)

    pts_prim = UsdGeom.Points.Define(stage, "/World/PointCloud")
    pts_prim.GetPointsAttr().Set(_pts_to_vt(points_usd))
    pts_prim.GetWidthsAttr().Set(Vt.FloatArray([0.005] * len(points_usd)))

    if len(colors) == len(points_usd):
        pv = UsdGeom.PrimvarsAPI(pts_prim).CreatePrimvar(
            "displayColor",
            Sdf.ValueTypeNames.Color3fArray,
            UsdGeom.Tokens.vertex,
        )
        pv.Set(_colors_to_vt(colors))

    c2w_poses = _load_camera_poses(camera_poses_path)
    if c2w_poses is not None:
        _add_cameras(stage, c2w_poses)

    stage.GetRootLayer().Save()
    return out_path


def export_to_usd_mesh(
    ply_path: str,
    export_dir: str,
    camera_poses_path: str | None = None,
    intrinsic_path: str | None = None,
    npz_dir: str | None = None,
    poisson_depth: int = 9,
) -> str:
    """Reconstruct a surface mesh from the streaming PLY and export to USD.

    Uses Open3D Poisson surface reconstruction. Vertex colours are transferred
    from the source point cloud. A UsdPhysics.CollisionAPI (triangle mesh) is
    applied so the asset is physics-ready in Omniverse.

    Returns path to the written .usd file.
    """
    _require_usd()
    _require_open3d()

    pcd = o3d.io.read_point_cloud(ply_path)

    # Poisson requires oriented normals
    pcd.estimate_normals(
        search_param=o3d.geometry.KDTreeSearchParamHybrid(radius=0.1, max_nn=30)
    )
    pcd.orient_normals_consistent_tangent_plane(100)

    mesh, densities = o3d.geometry.TriangleMesh.create_from_point_cloud_poisson(
        pcd, depth=poisson_depth, scale=1.1, linear_fit=False
    )

    # Remove low-density (floating) artefacts
    density_arr = np.asarray(densities)
    low_density_mask = density_arr < np.quantile(density_arr, 0.1)
    mesh.remove_vertices_by_mask(low_density_mask)

    # Transfer vertex colours from nearest point cloud neighbour
    pcd_tree = o3d.geometry.KDTreeFlann(pcd)
    src_colors = np.asarray(pcd.colors)
    mesh_verts = np.asarray(mesh.vertices)
    vertex_colors = np.zeros((len(mesh_verts), 3), dtype=np.float32)
    for vi, v in enumerate(mesh_verts):
        _, idx, _ = pcd_tree.search_knn_vector_3d(v, 1)
        if idx and len(src_colors):
            vertex_colors[vi] = src_colors[idx[0]]

    # CV world → USD world (Y-up)
    T = _cv_to_usd_world()
    verts_h = np.column_stack([mesh_verts, np.ones(len(mesh_verts))])
    verts_usd = (T @ verts_h.T).T[:, :3].astype(np.float32)
    faces = np.asarray(mesh.triangles)

    # Flip Y and Z flips two axes → preserves winding; no face reversal needed.

    os.makedirs(export_dir, exist_ok=True)
    out_path = os.path.join(export_dir, "scene_mesh.usd")
    stage = _setup_stage(out_path)

    mesh_prim = UsdGeom.Mesh.Define(stage, "/World/SceneMesh")
    mesh_prim.GetPointsAttr().Set(_pts_to_vt(verts_usd))
    mesh_prim.GetFaceVertexCountsAttr().Set(Vt.IntArray([3] * len(faces)))
    mesh_prim.GetFaceVertexIndicesAttr().Set(Vt.IntArray(faces.flatten().tolist()))

    pv = UsdGeom.PrimvarsAPI(mesh_prim).CreatePrimvar(
        "displayColor",
        Sdf.ValueTypeNames.Color3fArray,
        UsdGeom.Tokens.vertex,
    )
    pv.Set(_colors_to_vt(vertex_colors))

    # Physics: exact triangle-mesh collision
    UsdPhysics.CollisionAPI.Apply(mesh_prim.GetPrim())
    mesh_collision = UsdPhysics.MeshCollisionAPI.Apply(mesh_prim.GetPrim())
    mesh_collision.GetApproximationAttr().Set("none")

    c2w_poses = _load_camera_poses(camera_poses_path)
    if c2w_poses is not None:
        _add_cameras(stage, c2w_poses)

    stage.GetRootLayer().Save()
    return out_path
