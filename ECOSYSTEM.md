# Depth Anything V3 — Ecosystem Map

> Research date: 2026-05-20. Projects, issues, and benchmarks reflect the state of each repository at that time.

---

## Table of Contents

1. [What is ComfyUI?](#what-is-comfyui)
2. [ComfyUI Nodes for DA3](#comfyui-nodes-for-da3)
3. [ROS2 Integrations](#ros2-integrations)
4. [Blender Addon](#blender-addon)
5. [Video Viewers & Streaming Tools](#video-viewers--streaming-tools)
6. [Other Notable Projects](#other-notable-projects)
7. [Task-Based Recommendations](#task-based-recommendations)
8. [Quick Deployment Reference](#quick-deployment-reference)

---

## What is ComfyUI?

**ComfyUI** is a node-graph interface for running generative AI pipelines locally — primarily Stable Diffusion and its successors (SDXL, Flux, Wan). Instead of a form-based UI with tabs and buttons (like Automatic1111), ComfyUI exposes the entire generation pipeline as a visual directed-acyclic-graph (DAG): each node is one operation (load model, sample latents, decode image, estimate depth), and edges are data flows between them. This architecture is borrowed from tools like Blender's compositor or Unreal Engine Blueprints.

**Why it matters in the AI/diffusion space:**

- **Selective re-execution**: Only re-runs nodes whose inputs changed — 10–20% faster than Automatic1111 for iterative work.
- **Advanced techniques land here first**: ControlNet, IP-Adapter, AnimateDiff all appeared in ComfyUI before other UIs.
- **1000+ custom node packages** available via [ComfyUI Manager](https://github.com/ltdrdata/ComfyUI-Manager) (100k+ installs; incorporated into core ComfyUI in late 2025).
- **Scale**: 150k monthly active users, 50k Discord members, 88% of users install custom nodes.

**ComfyUI vs Automatic1111 at a glance:**

| Aspect | ComfyUI | Automatic1111 |
|--------|---------|---------------|
| Interface | Node graph (visual DAG) | Form-based (tabs & sliders) |
| Learning curve | Steep — technical users | Shallow — beginners |
| Flexibility | High — full pipeline control | Medium — preset workflows |
| Speed | 10–20% faster | Baseline |
| Ecosystem maturity | Growing fast (1000+ nodes) | More mature extensions |
| Advanced features timing | First | Follows ComfyUI |

For DA3 specifically, ComfyUI is where depth estimation gets composed with ControlNet for image generation, with SAM3 for segmentation, and with point-cloud exporters for 3D pipelines.

---

## ComfyUI Nodes for DA3

### 1. ComfyUI-DepthAnythingV3 — Main Node

**Repo**: [PozzettiAndrea/ComfyUI-DepthAnythingV3](https://github.com/PozzettiAndrea/ComfyUI-DepthAnythingV3)
**Install**: ComfyUI Manager → search "Depth Anything V3" | or `git clone` into `custom_nodes/`

The reference implementation. Exposes the full DA3 capability surface:

| Node | Purpose |
|------|---------|
| Depth Estimation | Single-image or multi-view depth |
| Multi-View Attention | Video-style cross-frame consistency |
| DA3 to Point Cloud | Outputs `.ply` geometry for export |
| Sky Segmentation | Masks sky before depth normalization |
| Camera Pose Estimation | Recovers intrinsics/extrinsics |
| Tiled Processing | High-res (>4K) without OOM |
| Mesh Generation | Bas-relief 3D from depth |

**Supported models** (7 variants, auto-downloaded from HuggingFace):

| Model | Params | Best for |
|-------|--------|----------|
| DA3-Small | 80M | Speed |
| DA3-Base | 120M | Balanced |
| DA3-Large | 350M | Quality |
| DA3-Giant | 1.15B | Max quality |
| DA3Mono-Large | 350M | Monocular single-image |
| DA3Metric-Large | 350M | Scale-aware (real-world units) |
| DA3Nested-Giant-Large | 1.4B | Metric + multi-view ensemble |

**VRAM floor**: Base=4GB+, Large=8GB+

**Open issues (12)** — key ones:

| # | Problem | Severity |
|---|---------|----------|
| #46 | Output fails to display despite successful generation | High |
| #45 | Installer damaged ComfyUI (removed sage/flashattention) | High |
| #43 | PreStartupScript fails: `No module named 'comfy_env'` | High (install) |
| #37 | Multi-view node processes frames independently, not as batch | Medium |
| #32 | AMD GPU (ROCm/HIP) incompatibility | Platform |
| #30 | Generated `.ply` files unreadable in common viewers | Medium |
| #51 | 12/16-bit image output requested | Feature |

**Verdict**: Best all-in-one entry point. 12 open issues is not alarming for an active node, but `comfy_env` errors (#43, #45) are a real install friction point — use ComfyUI Manager to avoid them.

---

### 2. ComfyUI-DepthAnythingV3-TBG — Normalization Fix

**Repo**: [Ltamann/ComfyUI-DepthAnythingV3-TBG](https://github.com/Ltamann/ComfyUI-DepthAnythingV3-TBG)
**Install**: Clone into `custom_nodes/`; models auto-download to `ComfyUI/models/depthanything3/`

**The problem this solves**: Raw DA3 output is linearly correct but normalizes sky to pure white. Feeding this into a standard ControlNet depth model breaks generation because ControlNet was trained on V2-style depth maps. This fork adds a **V2-Style Output Node** that clips and rescales the depth range to match what ControlNet expects.

**What's different from the main node:**
- Adds the V2-style normalization output node (the core fix)
- Proper sky-region clipping instead of white-out
- Integrates SAM3 for segmentation-aware workflows
- Same 7-model support as the main node

**Known gaps**: Sky segmentation and camera conditioning only available on select model variants (not Metric-Large).

**Verdict**: If you're using DA3 with **ControlNet or any diffusion workflow**, start here — not with the main node. The normalization difference is not a cosmetic detail; it's the difference between correct and broken depth conditioning.

---

### 3. ComfyUI-Depth-Anything-Tensorrt — Speed

**Repo**: [yuvraj108c/ComfyUI-Depth-Anything-Tensorrt](https://github.com/yuvraj108c/ComfyUI-Depth-Anything-Tensorrt)
**Install**: Clone + `pip install -r requirements.txt`; requires NVIDIA GPU

**What TensorRT does**: NVIDIA's inference optimization compiles ONNX models into hardware-specific execution engines, fusing operations and applying FP16 quantization. Result: **up to 14× faster** depth estimation with negligible quality loss.

**Nodes exposed:**

| Node | Purpose |
|------|---------|
| Depth Anything TensorRT (Basic) | Depth map output |
| Depth Anything TensorRT Advanced | Raw linear depth values |
| Depth Map Display | Visualization (colormap, contrast, gamma, inversion) |
| Depth Anything Engine Builder | In-ComfyUI ONNX→TRT conversion |

**Model coverage**: V1, V2, V3 (DA3Mono-Large, DA3Metric-Large), and Distill-Any-Depth — all via ONNX→TRT pipeline.

**Benchmarks:**

| Hardware | FPS | Notes |
|----------|-----|-------|
| H100 (FP16) | 213 | DA3-Small @ 1280×720 |
| RTX 4090 | 24–35 | V1 models |
| RTX 5090 | Tested/working | Latest test platform |

**Issues**: Well-maintained. Two historical issues both fixed:
- `nvidia-cuda-runtime-cu13` deprecation on Python 3.12 → fixed, use `nvidia-cuda-runtime`
- Engine continuously reloading on subsequent runs → fixed in PR #9

**Verdict**: The go-to speed layer for any NVIDIA GPU workflow. Requires engine build on first run (~5 min), then instant. Engine Builder node added in PR #15 makes this painless. **AMD users are excluded** — no ROCm path.

---

### 4. ComfyUI-Video-Depth-Anything — Temporal Consistency

**Repo**: [yuvraj108c/ComfyUI-Video-Depth-Anything](https://github.com/yuvraj108c/ComfyUI-Video-Depth-Anything)
**Install**: Clone + `pip install -r requirements.txt`

Unofficial ComfyUI wrapper for [Video Depth Anything (CVPR 2025 Highlight)](https://github.com/DepthAnything/Video-Depth-Anything). Addresses the biggest single failure mode of applying per-frame depth to video: **temporal flicker** — where depth values jump frame-to-frame even on static scenes.

**Nodes exposed:**
- `VideoDepthAnythingProcess` — main node
- Example workflow: `/workflows/video_depth_anything.json`

**Model variants (6):**

| Model | Notes |
|-------|-------|
| `video_depth_anything_vits/b/l.pth` | Relative depth |
| `metric_video_depth_anything_vits/b/l.pth` | Metric depth |

**Known constraints:**
- Large models require ≥24GB VRAM — use Small if constrained
- FP16 recommended for memory and speed
- Last tested: ComfyUI v0.8.2, RTX 5090, CUDA 13.0

**Verdict**: The right tool when your output is a video (not a still). Per-frame DA3 produces flickering depth that breaks most downstream video effects. This adds the temporal window that makes video usable.

---

### ComfyUI Node Selection Guide

| Task | Recommended Node |
|------|-----------------|
| ControlNet depth conditioning | **TBG** (normalization fix) |
| Maximum quality single image | **Main node** (DA3-Giant) |
| Batch / production throughput | **TensorRT** |
| Video with temporal consistency | **Video Depth Anything** |
| Point cloud / PLY export | **Main node** (DA3_ToPointCloud) |
| Metric depth (robotics, AR) | **Main node** or **TBG** with DA3Metric-Large |
| AMD GPU | **Main node** (only option; TensorRT excluded) |

---

## ROS2 Integrations

### 1. ros2-depth-anything-v3-trt — RWTH Aachen (Production)

**Repo**: [ika-rwth-aachen/ros2-depth-anything-v3-trt](https://github.com/ika-rwth-aachen/ros2-depth-anything-v3-trt)
**Author**: Institute for Automotive Engineering, RWTH Aachen University
**Language**: C++ ROS2 node
**Stars**: 459 | **Forks**: 51
**Contact**: opensource@ika.rwth-aachen.de

#### Architecture

```
Camera Image + CameraInfo
        ↓
  Preprocessing (CPU/GPU)
        ↓
  TensorRT C++ Inference (GPU)
        ↓
  Postprocessing:
    - Focal-length scaling: (fx+fy)/2 ÷ 300.0
    - Sky pixel → 99th-percentile depth
    - Cubic upscale to original resolution
        ↓
  Output: Float32 Depth Image + PointCloud2
```

#### Key Features
- **Metric depth output** with focal-length-based scaling (real-world units)
- **PointCloud2** generation included (RGB-colorized optional)
- FP16 and FP32 precision modes
- Configurable colormaps, sky handling, debug output
- ROS2 Jazzy on Ubuntu 24.04

#### Model Preparation (important friction point)
The ONNX export requires **manually patching** the official ByteDance model:
- Change autocast dtype from `bfloat16` → `float16`
- Ensure input dimensions are multiples of 14
- Outputs: `depth [B, 1, H, W]` + sky classification logits

Pre-built Docker image available:
```bash
docker pull tillbeemelmanns/ros2-depth-anything-v3:latest-dev
```

#### Performance
| Hardware | FPS |
|----------|-----|
| NVIDIA Quadro RTX 6000 | ~50 FPS |

No official Jetson benchmarks published.

#### Open Issues
- **#16** (open, March 2026): JetPack 6.2 / TensorRT 10.3 compatibility — indicates potential friction on latest Jetson toolchains.

#### Requirements
- CUDA 12.8.1+, TensorRT 10.9 (hard requirements)
- ROS2 Jazzy, Ubuntu 24.04
- Camera with calibration (CameraInfo topic required)
- Docker with NVIDIA runtime

#### Deployment Difficulty: **Moderate–High**

The ONNX preparation step, strict CUDA/TensorRT version pinning, and C++ colcon build add friction. The Docker image mitigates most of it but version-matching the base image to your driver stack is non-trivial.

```bash
# After ONNX model prep:
colcon build --packages-select depth_anything_v3 --cmake-args -DCMAKE_BUILD_TYPE=Release
source install/setup.bash
ros2 launch depth_anything_v3 depth_anything_v3.launch.py
```

#### Verdict
The **most production-complete DA3 ROS2 package**. Metric depth, PointCloud2, C++ performance, institutional maintenance — the right choice if you have enterprise GPUs and a DevOps team. The single-open-issue history and academic backing signal stability. The JetPack issue is worth watching if you intend Jetson deployment.

---

### 2. GerdsenAI Depth Anything 3 ROS2 Wrapper — Jetson-First

**Repo**: [GerdsenAI/GerdsenAI-Depth-Anything-3-ROS2-Wrapper](https://github.com/GerdsenAI/GerdsenAI-Depth-Anything-3-ROS2-Wrapper)
**Author**: GerdsenAI
**Language**: Python ROS2
**License**: MIT (wrapper) + model-dependent (Apache 2.0 for DA3-Small; CC-BY-NC-4.0 for Base/Large)

#### Architecture — Host-Container Split

This project solves a real Jetson problem: **Python TensorRT bindings are broken in containerized JetPack environments**. The solution: run TensorRT inference on the host and communicate with the ROS2 container via shared memory.

```
Host System (JetPack 6.x):
  TensorRT Inference Engine (~15ms inference)
        ↓ /dev/shm/da3 shared memory (~8ms IPC)
Docker Container:
  ROS2 Camera Drivers → Publisher
        ↓
  /depth (Float32) + /depth_colored (BGR8) + /confidence (Float32)
```

#### Key Features
- **One-command deployment**: `./run.sh` handles everything
- **Auto hardware detection**: selects DA3-Small/Base/Large based on available VRAM
- **Multi-distribution**: Humble, Jazzy, Iron
- **Camera-agnostic**: subscribes to any `/image_raw` topic
- Restart time after first build: ~10 seconds

#### Performance (Jetson Orin NX 16GB)
| Mode | FPS | Inference |
|------|-----|-----------|
| TensorRT FP16 | 43+ FPS | ~23ms |
| Camera-limited real-world | 23+ FPS | — |
| PyTorch FP32 (comparison) | ~5 FPS | ~153ms |

Memory: ~1.2GB (Nano), ~2.5GB (Orin AGX)

#### Open Issues
Zero open issues — but the project explicitly calls for test coverage on SharedMemory/TensorRT production paths. Real-world deployments confirmed on RTX 5060, Jetson Nano Orin, and Orin NX.

**Point cloud generation is not yet implemented** — a meaningful gap vs. RWTH.

#### Requirements
- JetPack 6.x (for Jetson) or CUDA 12.1+ x86
- TensorRT 10.3+ on host
- Docker with NVIDIA runtime
- cuDNN 9.x

#### Deployment Difficulty: **Low–Moderate**

```bash
git clone https://github.com/GerdsenAI/GerdsenAI-Depth-Anything-3-ROS2-Wrapper.git
cd GerdsenAI-Depth-Anything-3-ROS2-Wrapper
./run.sh
# First run: 15–20 min (Docker build + TRT engine compile)
# Subsequent: ~10 sec
```

#### Verdict
The **fastest path to DA3 on a Jetson robot**. The `./run.sh` abstraction hides all the TensorRT/Docker complexity. Zero open issues is a yellow flag (too new to have accumulated issues), but community adoption reports are positive. Missing: metric depth scaling and point cloud output. If you need those, use RWTH or add a postprocessing node yourself.

---

### ROS2 Project Comparison

| | RWTH Aachen | GerdsenAI |
|---|---|---|
| Language | C++ | Python |
| Target hardware | Enterprise GPUs (RTX 6000) | Jetson (Orin NX/AGX) |
| Performance | ~50 FPS (RTX 6000) | 43+ FPS (Orin NX FP16) |
| Metric depth | Yes (focal-length scaled) | No (relative only) |
| PointCloud2 | Yes | Not yet implemented |
| Deployment | Moderate–High | Low–Moderate |
| ROS2 distros | Jazzy | Humble, Jazzy, Iron |
| Open issues | 1 (TRT/JetPack compat) | 0 (coverage gaps) |
| Maintenance signal | Academic institution | Startup / community |
| Best for | Production RTX systems | Jetson prototyping |

---

## Blender Addon

**Repo**: [xy-gao/DA3-blender](https://github.com/xy-gao/DA3-blender)
**Install**: Download ZIP → Blender > Edit > Preferences > Add-ons > Install from Disk

A Blender addon that uses DA3 to reconstruct 3D geometry directly inside Blender from single or multi-image input.

**What it does:**
- Input: folder of images (single photo or image sequence)
- Runs DA3 inference to generate depth maps
- Outputs **point cloud geometry nodes** with materials inside Blender
- **Motion detection**: identifies moving objects across frames and animates them separately as distinct geometry
- **Filter Edges**: optional removal of pixels around sharp depth transitions (reduces noise at object boundaries)
- Resolution is configurable in multiples of 14 (default 504×504)

**Use cases:**
- Single-photo 3D reconstruction for concept art or scene layout
- Animated parallax effects from image sequences
- Depth-based matte/cut in compositing
- Base geometry for further sculpting or retopology

**Known limitations:**
- Output is a point cloud, not a mesh — requires additional steps (Poisson reconstruction, remesh) for clean surfaces
- Resolution granularity locked to multiples of 14 (DA3 architectural constraint)
- No real-time preview — inference runs per-request

**Deployment difficulty: Easy** — standard Blender addon install; DA3 model downloads automatically.

---

## Video Viewers & Streaming Tools

### 1. VideoDepthViewer3D — Real-Time WebXR Streaming

**Repo**: [amariichi/VideoDepthViewer3D](https://github.com/amariichi/VideoDepthViewer3D)

A Python backend + Three.js/WebXR frontend that takes an MP4 video, runs DA3Metric-Large on each frame in real time, and streams the depth mesh to a browser over WebSocket.

**Viewing modes:**
- **Normal (PC 2D/3D)**: Three.js depth mesh in browser
- **SBS Stereo (0DOF)**: Side-by-side stereo for passive 3D displays
- **VR (RawXR)**: WebXR rendering for VR headsets (experimental)

**Tech stack**: Python (DA3METRIC-LARGE inference) → WebSocket → Three.js/WebXR

**Deployment difficulty: Medium–Hard** — requires running a local Python server, a WebXR-capable browser, and sufficient GPU for real-time DA3Metric-Large inference.

**Verdict**: Most interesting for VR/3D display prototyping. The VR mode is explicitly experimental but represents a unique use case in the ecosystem — live depth-to-VR from video.

---

### 2. Video Depth Anything — Temporal Consistency (CVPR 2025)

**Repo**: [DepthAnything/Video-Depth-Anything](https://github.com/DepthAnything/Video-Depth-Anything)
**Paper**: CVPR 2025 Highlight
**HuggingFace Space**: [depth-anything/Video-Depth-Anything](https://huggingface.co/spaces/depth-anything/Video-Depth-Anything)

The academic successor to per-frame DA3 for video. Addresses the fundamental problem that single-image depth applied frame-by-frame produces flickering/inconsistent depth maps even on static scenes.

**How it works:**
- Maintains a hidden-state cache across frames
- Streaming mode: processes one frame at a time, carries temporal context forward
- Handles arbitrarily long videos without quality degradation

**Model variants**: ViT-S/B/L, metric variants for each size

**Deployment difficulty: Easy** — web demo on HuggingFace requires no setup; local install follows standard DA2 pattern.

**Verdict**: The canonical answer to "how do I get consistent depth on video?" The ComfyUI wrapper (Section 4 above) packages this for pipeline use. If your project outputs video depth maps, this is the model to use — not per-frame DA3.

---

### 3. Official DA3 Gradio Demo

**Repo**: [ByteDance-Seed/Depth-Anything-3](https://github.com/ByteDance-Seed/depth-anything-3) (built-in)
**HuggingFace Space**: [depth-anything/depth-anything-3](https://huggingface.co/spaces/depth-anything/depth-anything-3)

The fastest way to test DA3 — no install required on HuggingFace. For local use:

```bash
da3 gradio --model-dir <path> --workspace-dir <path> --gallery-dir <path>
```

Includes gallery visualization, comparison tools, and multi-view input support.

**Deployment difficulty: Trivial** (web) / **Easy** (local CLI).

---

## Other Notable Projects

### awesome-depth-anything-3 — Python Wrapper

**Repo**: [Aedelon/awesome-depth-anything-3](https://github.com/Aedelon/awesome-depth-anything-3)
**PyPI**: `pip install awesome-depth-anything-3`

A simplified API layer over the official ByteDance repo. Provides metric depth, point cloud generation, camera pose estimation, and 3DGS generation from single images in a few lines of Python. Good entry point for projects that don't need ComfyUI or ROS.

---

### DA3 DeepStream Integration

**Repo**: [Raessan/depth_anything_v3_deepstream](https://github.com/Raessan/depth_anything_v3_deepstream)

NVIDIA DeepStream 8.0 integration — supports USB cameras, video files, images, and RTSP streams. Targets both desktop GPUs and Jetson. Fills the gap between bare TensorRT and a full media pipeline.

**Deployment difficulty: Hard** — requires NVIDIA DeepStream SDK installation.

---

### Rerun Visualization

**Repo**: [rerun-io/prompt-da](https://github.com/rerun-io/prompt-da)

PromptDepthAnything demo with Rerun-based 3D visualization for 4K metric depth, point clouds, and 3D reconstruction. Uses Pixi for environment management.

```bash
pixi run app
```

Good for data exploration and debugging depth output quality before integrating into a pipeline.

---

## Task-Based Recommendations

| Task | Best Tool | Why |
|------|-----------|-----|
| ControlNet / image generation | **ComfyUI TBG node** | V2-style normalization; raw DA3 breaks diffusion workflows |
| Maximum depth quality (still) | **ComfyUI Main, DA3-Giant** | Largest model, 1.15B params |
| Fast batch inference | **ComfyUI TensorRT node** | 14× speedup; in-graph engine builder |
| Consistent video depth | **Video Depth Anything** | CVPR 2025; temporal cache eliminates flicker |
| 3D point cloud / PLY export | **ComfyUI Main** (DA3_ToPointCloud) | Direct PLY output; importable to Blender/Meshlab |
| Blender 3D from photo | **DA3-blender addon** | Native Blender integration; motion detection |
| VR depth visualization | **VideoDepthViewer3D** | Only tool with WebXR streaming from DA3 |
| ROS2 on enterprise GPU | **RWTH Aachen (TRT)** | Metric depth + PointCloud2 + C++ performance |
| ROS2 on Jetson | **GerdsenAI wrapper** | `./run.sh` one-command; 43+ FPS on Orin NX |
| Quick test / no install | **HuggingFace Space** | Zero setup |
| Scripted Python pipeline | **awesome-depth-anything-3** | `pip install`; clean API |
| RTSP / camera stream | **DeepStream integration** | Media pipeline with GPU inference |

---

## Quick Deployment Reference

| Project | Install complexity | Time to first result |
|---------|-------------------|----------------------|
| HuggingFace Space (DA3) | None | < 1 min |
| awesome-depth-anything-3 | `pip install` | ~5 min |
| DA3-blender addon | ZIP install | ~5 min |
| ComfyUI TBG node | ComfyUI Manager | ~10 min |
| ComfyUI TensorRT node | Clone + engine build | ~15 min |
| Video Depth Anything (local) | `pip install` | ~10 min |
| VideoDepthViewer3D | Local server + WebXR browser | ~20 min |
| GerdsenAI ROS2 wrapper | `./run.sh` | 15–20 min (first run) |
| RWTH Aachen ROS2 | ONNX prep + Docker + colcon | 1–2 hours |
| DeepStream integration | DeepStream SDK install | 2+ hours |

---

*Sources: official repositories, GitHub issues, ROS Discourse threads, ComfyUI documentation, and CVPR/arXiv papers cited inline.*
