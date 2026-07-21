#!/usr/bin/env bash
# da3_batch.sh — Run da3_run.sh on every image folder under DATA_DIR,
# for each parameter configuration defined in CONFIGS.
#
# Structure expected:
#   DATA_DIR/
#   ├── indoor/
#   │   ├── img-rgb-png_...        ← processed
#   │   └── img-rgb-png_..._da3_output*  ← skipped
#   └── outdoor/
#       └── ...
#
# Each CONFIGS entry is "NUM_MAX_POINTS USE_RAY_POSE".
# Each config produces a distinct output folder (encoded in the name by da3_run.sh),
# so re-running with a different config never overwrites previous results.
#
# A run is skipped if its output folder already contains scene.glb (success marker).
#
# Usage:
#   ./da3_batch.sh [--dry-run] [data-dir]
#
#   --dry-run   Print what would run without executing anything
#   data-dir    Root containing indoor/ and outdoor/ (default: $DATA_DIR env or ./data)
#
# Examples:
#   ./da3_batch.sh /path/to/data
#   ./da3_batch.sh --dry-run
#   DATA_DIR=/mnt/dataset ./da3_batch.sh

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
DA3_RUN="$SCRIPT_DIR/da3_run.sh"

# ── Parameter configurations to test ────────────────────────────────────────
# Format: "NUM_MAX_POINTS USE_RAY_POSE"
# Add or remove lines to change what gets tested.
CONFIGS=(
    "1000000 false"   # default  → *_da3_output/
    "2000000 false"   # 2M pts   → *_da3_output_2mpts/
    "1000000 true"    # ray pose → *_da3_output_raypose/
    "2000000 true"    # 2M+ray   → *_da3_output_2mpts_raypose/
)

# ── Helpers ──────────────────────────────────────────────────────────────────
DRY_RUN=false
DATA_DIR="${DATA_DIR:-}"

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=true ;;
        *)         DATA_DIR="$arg" ;;
    esac
done

if [ -z "$DATA_DIR" ]; then
    echo "Error: no data-dir provided. Pass it as an argument or set \$DATA_DIR." >&2
    echo "Usage: $0 [--dry-run] <data-dir>" >&2
    exit 1
fi

DATA_DIR=$(realpath "$DATA_DIR")

if [ ! -d "$DATA_DIR" ]; then
    echo "Error: data-dir not found: $DATA_DIR" >&2
    exit 1
fi

# Replicate da3_run.sh's folder-naming logic so we can predict the output path
# and skip completed runs without re-running da3_run.sh.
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

output_dir_for() {
    local folder="$1" pts="$2" ray="$3"
    local parent name tag=""
    parent=$(dirname "$folder")
    name=$(basename "$folder")
    [ "$pts" != "1000000" ] && tag+="_$(format_pts "$pts")pts"
    [ "$ray" = "true" ]     && tag+="_raypose"
    echo "${parent}/${name}_da3_output${tag}"
}

# ── Discover folders ─────────────────────────────────────────────────────────
# Collect all immediate subdirectories of indoor/ and outdoor/ that:
#   - do not end with _da3_output (or _da3_output_*)
#   - contain at least one image file
mapfile -t INPUT_FOLDERS < <(
    find "$DATA_DIR/indoor" "$DATA_DIR/outdoor" \
        -mindepth 1 -maxdepth 1 -type d \
        ! -name '*_da3_output*' \
    | sort
)

if [ ${#INPUT_FOLDERS[@]} -eq 0 ]; then
    echo "No image folders found under $DATA_DIR/{indoor,outdoor}." >&2
    exit 1
fi

TOTAL_FOLDERS=${#INPUT_FOLDERS[@]}
TOTAL_CONFIGS=${#CONFIGS[@]}
TOTAL_RUNS=$(( TOTAL_FOLDERS * TOTAL_CONFIGS ))

# ── Summary ──────────────────────────────────────────────────────────────────
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo " DA3 Batch Runner"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo " Data dir:   $DATA_DIR"
echo " Folders:    $TOTAL_FOLDERS"
echo " Configs:    $TOTAL_CONFIGS"
echo " Total runs: $TOTAL_RUNS"
[ "$DRY_RUN" = "true" ] && echo " Mode:       DRY-RUN (nothing will execute)"
echo ""
echo " Configs:"
for cfg in "${CONFIGS[@]}"; do
    read -r pts ray <<< "$cfg"
    tag=""
    [ "$pts" != "1000000" ] && tag+=" pts=$(format_pts "$pts")"
    [ "$ray" = "true" ]     && tag+=" ray_pose=true"
    [ -z "$tag" ]           && tag=" (defaults)"
    echo "   •${tag}"
done
echo ""
echo " Folders:"
for f in "${INPUT_FOLDERS[@]}"; do
    echo "   • $(realpath --relative-to="$DATA_DIR" "$f")"
done
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# ── Run ──────────────────────────────────────────────────────────────────────
RUN_IDX=0
SKIPPED=0
FAILED=0
COMPLETED=0
BATCH_START=$(date +%s)

for folder in "${INPUT_FOLDERS[@]}"; do
    for cfg in "${CONFIGS[@]}"; do
        read -r pts ray <<< "$cfg"
        RUN_IDX=$(( RUN_IDX + 1 ))

        OUT_DIR=$(output_dir_for "$folder" "$pts" "$ray")
        FOLDER_LABEL=$(realpath --relative-to="$DATA_DIR" "$folder")
        CFG_LABEL="pts=$(format_pts "$pts") ray=${ray}"

        echo "─── [$RUN_IDX/$TOTAL_RUNS] $FOLDER_LABEL | $CFG_LABEL ───"

        # Skip if already completed (scene.glb is the success marker)
        if [ -f "$OUT_DIR/scene.glb" ]; then
            echo "  → SKIP (already done: $OUT_DIR)"
            SKIPPED=$(( SKIPPED + 1 ))
            echo ""
            continue
        fi

        echo "  Output: $OUT_DIR"

        if [ "$DRY_RUN" = "true" ]; then
            echo "  → DRY-RUN: NUM_MAX_POINTS=$pts USE_RAY_POSE=$ray $DA3_RUN $folder"
            echo ""
            continue
        fi

        RUN_START=$(date +%s)
        set +e
        NUM_MAX_POINTS="$pts" USE_RAY_POSE="$ray" "$DA3_RUN" "$folder"
        EXIT_CODE=$?
        set -e
        RUN_END=$(date +%s)
        ELAPSED=$(( RUN_END - RUN_START ))

        if [ $EXIT_CODE -eq 0 ]; then
            COMPLETED=$(( COMPLETED + 1 ))
            echo "  → DONE in ${ELAPSED}s ($(( ELAPSED / 60 ))m$(( ELAPSED % 60 ))s)"
        else
            FAILED=$(( FAILED + 1 ))
            echo "  → FAILED (exit $EXIT_CODE) after ${ELAPSED}s — continuing batch"
        fi
        echo ""
    done
done

# ── Final report ─────────────────────────────────────────────────────────────
BATCH_END=$(date +%s)
BATCH_ELAPSED=$(( BATCH_END - BATCH_START ))

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo " Batch complete"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo " Total time:  ${BATCH_ELAPSED}s ($(( BATCH_ELAPSED / 60 ))m$(( BATCH_ELAPSED % 60 ))s)"
echo " Completed:   $COMPLETED"
echo " Skipped:     $SKIPPED  (already had scene.glb)"
echo " Failed:      $FAILED"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
[ $FAILED -gt 0 ] && exit 1 || exit 0
