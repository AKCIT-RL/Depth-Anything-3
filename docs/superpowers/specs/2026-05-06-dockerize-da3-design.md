# Dockerize DA3 CLI — Design Spec

**Date:** 2026-05-06
**Status:** Approved

## Goal

Run the `da3` CLI inside a Docker container with GPU access, mounting host image folders and the local HuggingFace model cache.

## Approach

Dockerfile + docker-compose (Option B). A single image bundles the project code and exposes `da3` as the entrypoint. `docker-compose.yml` pre-wires GPU, volume mounts, and default env vars so the container is invoked with minimal flags.

## Image

- **Base:** `pytorch/pytorch:2.0.1-cuda11.7-cudnn8-runtime`
  - Matches the host environment (CUDA 11.7, PyTorch 2.0.1) to avoid version mismatches.
- **System deps:** `git`, `libgl1-mesa-glx`, `libglib2.0-0` (required by OpenCV)
- **Python deps:** `pip install xformers==0.0.20` (pre-built wheel for this CUDA/torch combo), then `pip install -e .`
  - `gsplat` is excluded — optional gaussian head requires a full build toolchain and is not needed for CLI use
- **Entrypoint:** `da3`
- **Working directory:** `/app`

## docker-compose.yml

Single service `da3`:

- **GPU:** full access via `deploy.resources.reservations.devices` (driver: nvidia, count: all, capabilities: [gpu])
- **Volumes:**
  - `${HF_CACHE:-~/.cache/huggingface}` → `/root/.cache/huggingface` (read-write; populates on first run if model not yet cached)
  - `${INPUT_DIR}` → `/data/input` (host image folder)
  - `${OUTPUT_DIR}` → `/data/output` (export destination)
- **env_file:** `.env` (gitignored, machine-local)
- **No default command** — subcommand passed at runtime

### Example invocation

```bash
docker compose run --rm da3 auto /data/input \
    --export-dir /data/output \
    --export-format glb
```

## .env file

```dotenv
INPUT_DIR=/home/saraiva/Documents/ACKIT/GemeoDigital/3DGS/dataset/external_datasets/Temple
OUTPUT_DIR=/home/saraiva/Documents/ACKIT/GemeoDigital/3DGS/dataset/external_datasets/Temple/da3_output
HF_CACHE=~/.cache/huggingface
# Uncomment if using HF mirror:
# HF_ENDPOINT=https://hf-mirror.com
```

## .dockerignore

Excludes to keep build context small:

```
assets/
workspace/
notebooks/
.git/
**/__pycache__/
*.pyc
```

## Error handling & build notes

- `xformers==0.0.20` is pinned to the pre-built wheel matching torch 2.0.1 + CUDA 11.7 — avoids source compilation failures
- `gsplat` excluded intentionally (optional, build-toolchain-heavy)
- `.env` is added to `.gitignore` so host paths are not committed
- Model is never baked into the image; HF cache volume ensures it is downloaded once and reused

## Files to create

| File | Purpose |
|------|---------|
| `Dockerfile` | Image definition |
| `docker-compose.yml` | Service, GPU, volumes |
| `.env.example` | Template for local `.env` |
| `.dockerignore` | Trim build context |
