#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

source ~/tools/Xilinx/Vivado/2018.3/settings64.sh

PYTHON="${PYTHON:-/home/lfwang/.conda/envs/chipds/bin/python3}"
exec "$PYTHON" -u experiments/2026-12-07_dse_10x256-packing-saif/scripts/run_p3_dse.py "$@"
