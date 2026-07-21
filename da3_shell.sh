#!/usr/bin/env bash
# Drop into an interactive bash shell inside the DA3 container.
#
# Usage:
#   ./da3_shell.sh                          # uses INPUT_DIR/OUTPUT_DIR from .env
#   ./da3_shell.sh <input_dir>              # custom input, output next to input
#   ./da3_shell.sh <input_dir> <output_dir> # custom both
#
# Inside the container:
#   /data/input/   → your input directory
#   /data/output/  → your output directory

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ENV_FILE="$SCRIPT_DIR/.env"

# ── Resolve INPUT_DIR ─────────────────────────────────────────────────────────
if [ $# -ge 1 ]; then
    INPUT_DIR=$(realpath "$1")
else
    INPUT_DIR=$(grep -E '^INPUT_DIR=' "$ENV_FILE" 2>/dev/null | cut -d= -f2- | tr -d '"' | tr -d "'")
    INPUT_DIR=$(eval echo "$INPUT_DIR")  # expand ~ if present
fi

# ── Resolve OUTPUT_DIR ────────────────────────────────────────────────────────
if [ $# -ge 2 ]; then
    OUTPUT_DIR=$(realpath "$2")
elif [ $# -eq 1 ]; then
    OUTPUT_DIR="${INPUT_DIR}/da3_output"
else
    OUTPUT_DIR=$(grep -E '^OUTPUT_DIR=' "$ENV_FILE" 2>/dev/null | cut -d= -f2- | tr -d '"' | tr -d "'")
    OUTPUT_DIR=$(eval echo "$OUTPUT_DIR")
fi

mkdir -p "$OUTPUT_DIR"

echo "┌─ DA3 shell ────────────────────────────────────────┐"
echo "│  /data/input/  → $INPUT_DIR"
echo "│  /data/output/ → $OUTPUT_DIR"
echo "└────────────────────────────────────────────────────┘"
echo ""

INPUT_DIR="$INPUT_DIR" OUTPUT_DIR="$OUTPUT_DIR" \
docker compose -f "$SCRIPT_DIR/docker-compose.yml" run --rm \
    --entrypoint bash \
    -e PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True \
    da3
