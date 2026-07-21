#!/usr/bin/env bash
# Run DA3 reconstruction on a video, image, or image folder.
# Saves output to a sibling folder named <input>_da3_output/.
#
# Standard mode (two-pass, sampled frames):
#   Pass 1 — glb + depth_vis + mini_npz  (no GS branch)
#   Pass 2 — gs_video + gs_ply           (GS branch on)
#
# Streaming mode (--streaming):
#   Processes ALL frames via da3_streaming (chunk_size=30, fits 12 GB VRAM).
#   Outputs: combined point cloud PLY + per-frame depth/poses.
#   Requires: da3_streaming/weights/ downloaded first.
#
# Usage:
#   ./da3_run.sh [--streaming] <path-to-video|image|image-folder>
#
# Env overrides (standard mode):
#   MAX_FRAMES=50          frames for pass 1 (scene / depth)
#   MAX_FRAMES_GS=15       frames for pass 2 (Gaussian Splatting)
#   PROCESS_RES=252        resolution for pass 1
#   PROCESS_RES_GS=252     resolution for pass 2
#   NUM_MAX_POINTS=1000000 max points in the GLB point cloud (default 1M)
#   USE_RAY_POSE=true      use ray-based pose estimation (heavier, can improve accuracy)
#
# Non-default NUM_MAX_POINTS or USE_RAY_POSE values are encoded in the output
# folder name so each configuration produces a distinct folder, e.g.:
#   myscene_da3_output            (defaults)
#   myscene_da3_output_5mpts      (5M points)
#   myscene_da3_output_raypose    (ray pose enabled)
#   myscene_da3_output_5mpts_raypose

set -euo pipefail

# ── Parse flags ───────────────────────────────────────────────────────────────
STREAMING=false
POSITIONAL=()
for arg in "$@"; do
    case "$arg" in
        --streaming) STREAMING=true ;;
        *)           POSITIONAL+=("$arg") ;;
    esac
done
set -- "${POSITIONAL[@]+"${POSITIONAL[@]}"}"

MAX_FRAMES="${MAX_FRAMES:-50}"
MAX_FRAMES_GS="${MAX_FRAMES_GS:-15}"
PROCESS_RES="${PROCESS_RES:-252}"
PROCESS_RES_GS="${PROCESS_RES_GS:-252}"
NUM_MAX_POINTS="${NUM_MAX_POINTS:-1000000}"
USE_RAY_POSE="${USE_RAY_POSE:-false}"
MODEL="depth-anything/DA3-GIANT-1.1"
STREAMING_CONFIG="/app/da3_streaming/configs/rtx3060.yaml"

# Format a point count as a human-readable suffix (e.g. 5000000 → 5m, 500000 → 500k)
format_pts() {
    awk -v n="$1" 'BEGIN {
        if (n >= 1000000) {
            v = n / 1000000
            if (v == int(v)) printf "%dm", v
            else printf "%.1fm", v
        } else if (n >= 1000) {
            v = n / 1000
            if (v == int(v)) printf "%dk", v
            else printf "%.1fk", v
        } else {
            printf "%dpts", n
        }
    }'
}

INPUT=$(realpath "${1:?Usage: $0 [--streaming] <video|image|image-folder>}")
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

# ── Cleanup ──────────────────────────────────────────────────────────────────
CLEANUP_DIRS=()
MONITOR_PIDS=()
cleanup() {
    for pid in "${MONITOR_PIDS[@]+"${MONITOR_PIDS[@]}"}"; do kill "$pid" 2>/dev/null || true; done
    for d in "${CLEANUP_DIRS[@]+"${CLEANUP_DIRS[@]}"}"; do rm -rf "$d" 2>/dev/null || true; done
}
trap cleanup EXIT

# ── Resource monitoring ───────────────────────────────────────────────────────
MONITOR_LOG=$(mktemp /tmp/da3_monitor_XXXX.log)
CLEANUP_DIRS+=("$MONITOR_LOG")

monitor_start() {
    while true; do
        GPU_UTIL=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null | head -1 || echo "N/A")
        GPU_MEM=$(nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -d ' ' | tr ',' '/' || echo "N/A")
        CPU_LOAD=$(awk '{printf "%.0f", $1*100/'"$(nproc)"'}' /proc/loadavg 2>/dev/null || echo "N/A")
        RAM=$(free -m 2>/dev/null | awk '/^Mem:/{printf "%dM/%dM", $3, $2}' || echo "N/A")
        printf '%s GPU=%s%% GMem=%sMiB CPU=%s%% RAM=%s\n' \
            "$(date +%H:%M:%S)" "$GPU_UTIL" "$GPU_MEM" "$CPU_LOAD" "$RAM" >> "$MONITOR_LOG"
        sleep 2
    done
}

monitor_report() {
    local label="$1" start_ts="$2" end_ts="$3"
    local elapsed=$(( end_ts - start_ts ))
    echo "  Time:     ${elapsed}s ($(( elapsed / 60 ))m$(( elapsed % 60 ))s)"
    if [ -s "$MONITOR_LOG" ]; then
        local peak_gpu peak_mem_used peak_mem_tot peak_cpu peak_ram
        peak_gpu=$(awk '{print $2}' "$MONITOR_LOG" | grep -oP '\d+' | sort -n | tail -1 || true)
        peak_mem_used=$(awk '{print $3}' "$MONITOR_LOG" | grep -oP '\d+(?=/)' | sort -n | tail -1 || true)
        peak_mem_tot=$(awk '{print $3}' "$MONITOR_LOG" | grep -oP '(?<=/)\d+(?=MiB)' | sort -n | tail -1 || true)
        peak_cpu=$(awk '{print $4}' "$MONITOR_LOG" | grep -oP '\d+' | sort -n | tail -1 || true)
        peak_ram=$(awk '{print $5}' "$MONITOR_LOG" | grep -oP '\d+(?=M/)' | sort -n | tail -1 || true)
        echo "  Peak GPU: ${peak_gpu:-?}% utilization | ${peak_mem_used:-?}/${peak_mem_tot:-?} MiB VRAM"
        echo "  Peak CPU: ${peak_cpu:-?}%"
        echo "  Peak RAM: ${peak_ram:-?} MiB used"
    fi
    > "$MONITOR_LOG"
}

# ── Helper: build a uniform sample symlink dir ───────────────────────────────
make_sample() {
    local src="$1" parent="$2" name="$3" max_n="$4" tag="$5"
    mapfile -t ALL < <(
        find "$src" -maxdepth 1 -type f \
            \( -iname "*.png" -o -iname "*.jpg" -o -iname "*.jpeg" \
               -o -iname "*.webp" -o -iname "*.bmp" -o -iname "*.tiff" \) \
        | sort
    )
    local total=${#ALL[@]}
    local sdir="${parent}/.da3_sample_${tag}_$$"
    mkdir -p "$sdir"
    CLEANUP_DIRS+=("$sdir")
    local step=$(( (total + max_n - 1) / max_n ))
    [ "$step" -lt 1 ] && step=1
    local count=0
    for (( i=0; i<total && count<max_n; i+=step )); do
        ln -s "../${name}/$(basename "${ALL[$i]}")" "$sdir/"
        count=$(( count + 1 ))
    done
    echo "${total}|${sdir}"
}

# ── Docker run helpers ────────────────────────────────────────────────────────
da3_run() {
    INPUT_DIR="$INPUT_DIR" OUTPUT_DIR="$OUTPUT_DIR" \
    docker compose -f "$SCRIPT_DIR/docker-compose.yml" run --rm \
        -e PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True \
        da3 "$@"
}

da3_stream() {
    INPUT_DIR="$INPUT_DIR" OUTPUT_DIR="$OUTPUT_DIR" \
    docker compose -f "$SCRIPT_DIR/docker-compose.yml" run --rm \
        --entrypoint python \
        -w /app/da3_streaming \
        -e PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True \
        da3 da3_streaming.py "$@"
}

# ── Resolve input → host dirs and container paths ────────────────────────────
if [ -f "$INPUT" ]; then
    if [ "$STREAMING" = true ]; then
        echo "Error: --streaming requires a folder of images, not a single file." >&2
        exit 1
    fi
    INPUT_DIR=$(dirname "$INPUT")
    BASENAME=$(basename "$INPUT")
    NAME="${BASENAME%.*}"
    CONTAINER_P1="/data/input/$BASENAME"
    CONTAINER_P2="/data/input/$BASENAME"
    echo "Input:  $INPUT (file)"
else
    INPUT_DIR=$(dirname "$INPUT")
    INPUT_NAME=$(basename "$INPUT")
    NAME="$INPUT_NAME"

    if [ "$STREAMING" = true ]; then
        NUM_TOTAL=$(find "$INPUT" -maxdepth 1 -type f \
            \( -iname "*.png" -o -iname "*.jpg" -o -iname "*.jpeg" \
               -o -iname "*.webp" -o -iname "*.bmp" -o -iname "*.tiff" \) \
            | wc -l)
        CONTAINER_INPUT="/data/input/$INPUT_NAME"
        echo "Input:         $INPUT"
        echo "Total frames:  $NUM_TOTAL (all will be processed)"
        echo "Mode:          streaming (chunk_size=30, overlap=15)"
    else
        IFS='|' read -r NUM_P1 SDIR_P1 < <(make_sample "$INPUT" "$INPUT_DIR" "$INPUT_NAME" "$MAX_FRAMES"    "p1")
        IFS='|' read -r NUM_P2 SDIR_P2 < <(make_sample "$INPUT" "$INPUT_DIR" "$INPUT_NAME" "$MAX_FRAMES_GS" "p2")
        CONTAINER_P1="/data/input/$(basename "$SDIR_P1")"
        CONTAINER_P2="/data/input/$(basename "$SDIR_P2")"
        echo "Input:        $INPUT"
        echo "Pass 1 frames: ${NUM_P1} total → ${MAX_FRAMES} sampled @ ${PROCESS_RES}p"
        echo "Pass 2 frames: ${NUM_P2} total → ${MAX_FRAMES_GS} sampled @ ${PROCESS_RES_GS}p (GS)"
    fi
fi

# Build a parameter tag so each distinct config gets its own folder
PARAM_TAG=""
if [ "$NUM_MAX_POINTS" != "1000000" ]; then
    PARAM_TAG+="_$(format_pts "$NUM_MAX_POINTS")pts"
fi
[ "$USE_RAY_POSE" = "true" ] && PARAM_TAG+="_raypose"

OUTPUT_DIR="${INPUT_DIR}/${NAME}_da3_output${PARAM_TAG}"
mkdir -p "$OUTPUT_DIR"
echo "Output:       $OUTPUT_DIR"
[ -n "$PARAM_TAG" ] && echo "Params:       pts=$(format_pts "$NUM_MAX_POINTS") ray_pose=${USE_RAY_POSE}"
echo ""

# ════════════════════════════════════════════════════════════════════════════════
# STREAMING MODE
# ════════════════════════════════════════════════════════════════════════════════
if [ "$STREAMING" = true ]; then
    echo "━━━ DA3-Streaming: all frames @ chunk_size=30 ━━━"
    monitor_start &
    MONITOR_PIDS+=($!)
    T_START=$(date +%s)

    da3_stream \
        --image_dir "$CONTAINER_INPUT" \
        --config "$STREAMING_CONFIG" \
        --output_dir /data/output

    T_END=$(date +%s)
    kill "${MONITOR_PIDS[-1]}" 2>/dev/null || true; unset 'MONITOR_PIDS[-1]'
    echo ""
    echo "Streaming stats:"
    monitor_report "Streaming" "$T_START" "$T_END"

    TOTAL=$(( T_END - T_START ))
    echo ""
    echo "━━━ Done ━━━"
    echo "  Total time: ${TOTAL}s ($(( TOTAL / 60 ))m$(( TOTAL % 60 ))s)"
    echo "  Results in: $OUTPUT_DIR"
    echo ""
    echo "  scene.glb             → 3D point cloud + cameras (sampled frames)"
    echo "  depth_vis/            → per-frame RGB + depth side-by-side (sampled frames)"
    echo "  scene_pointcloud.usd  → Omniverse point cloud asset (Y-up)"
    echo "  scene_mesh.usd        → Omniverse mesh asset (Poisson) + physics collision"
    echo "  pcd/combined_pcd.ply  → full scene point cloud (all frames)"
    echo "  camera_poses.txt      → per-frame extrinsics (C2W 4×4)"
    echo "  intrinsic.txt         → per-frame intrinsics (fx fy cx cy)"
    echo "  results_output/       → per-frame depth + confidence NPZ"
    exit 0
fi

# ════════════════════════════════════════════════════════════════════════════════
# STANDARD MODE (two-pass)
# ════════════════════════════════════════════════════════════════════════════════
RAY_POSE_FLAG=()
[ "$USE_RAY_POSE" = "true" ] && RAY_POSE_FLAG=(--use-ray-pose)

echo "━━━ Pass 1/2: scene (glb + depth_vis + mini_npz) @ ${PROCESS_RES}p, ${MAX_FRAMES} frames ━━━"
monitor_start &
MONITOR_PIDS+=($!)
T1_START=$(date +%s)

da3_run auto "$CONTAINER_P1" \
    --export-dir /data/output \
    --export-format "glb-depth_vis-mini_npz" \
    --process-res "$PROCESS_RES" \
    --num-max-points "$NUM_MAX_POINTS" \
    "${RAY_POSE_FLAG[@]}" \
    --model-dir "$MODEL" \
    --auto-cleanup

T1_END=$(date +%s)
kill "${MONITOR_PIDS[-1]}" 2>/dev/null || true; unset 'MONITOR_PIDS[-1]'
echo ""
echo "Pass 1 stats:"
monitor_report "Pass 1" "$T1_START" "$T1_END"

echo ""
echo "━━━ Pass 2/2: Gaussian Splatting (gs_video + gs_ply) @ ${PROCESS_RES_GS}p, ${MAX_FRAMES_GS} frames ━━━"
monitor_start &
MONITOR_PIDS+=($!)
T2_START=$(date +%s)

da3_run auto "$CONTAINER_P2" \
    --export-dir /data/output \
    --export-format "gs_video-gs_ply" \
    --infer-gs \
    --process-res "$PROCESS_RES_GS" \
    --num-max-points "$NUM_MAX_POINTS" \
    "${RAY_POSE_FLAG[@]}" \
    --model-dir "$MODEL" \
    --no-cleanup

T2_END=$(date +%s)
kill "${MONITOR_PIDS[-1]}" 2>/dev/null || true; unset 'MONITOR_PIDS[-1]'
echo ""
echo "Pass 2 stats:"
monitor_report "Pass 2" "$T2_START" "$T2_END"

TOTAL=$(( T2_END - T1_START ))
echo ""
echo "━━━ Done ━━━"
echo "  Total time: ${TOTAL}s ($(( TOTAL / 60 ))m$(( TOTAL % 60 ))s)"
echo "  Results in: $OUTPUT_DIR"
echo ""
echo "  scene.glb          → 3D point cloud + cameras"
echo "  depth_vis/         → per-frame RGB + depth (${MAX_FRAMES} frames)"
echo "  exports/mini_npz/  → raw depth + poses"
echo "  gs_video/*.mp4     → novel view synthesis fly-through"
echo "  gs_ply/0000.ply    → 3D Gaussians"
