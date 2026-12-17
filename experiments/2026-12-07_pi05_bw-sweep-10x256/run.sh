#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

source /usr/share/Modules/init/bash
module load synopsys/vcs/P-2019.06-SP2-9

PYTHON="${PYTHON:-/home/lfwang/.conda/envs/chipds/bin/python3}"
[ -x "$PYTHON" ] || PYTHON=python3
exec "$PYTHON" -u experiments/2026-12-07_pi05_bw-sweep-10x256/scripts/run_bw_sweep.py "$@"
