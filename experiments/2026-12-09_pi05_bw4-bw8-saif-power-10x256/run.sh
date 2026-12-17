#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

if ! command -v vcs >/dev/null 2>&1; then
    source /usr/share/Modules/init/bash
    module load synopsys/vcs/P-2019.06-SP2-9 < /dev/null
fi
if [[ -z "${XILINX_VIVADO:-}" ]]; then
    source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh" < /dev/null
fi

PYTHON="${PYTHON:-/home/lfwang/.conda/envs/chipds/bin/python3}"
exec "$PYTHON" -u experiments/2026-12-09_pi05_bw4-bw8-saif-power-10x256/scripts/run_bw_saif_power.py "$@"
