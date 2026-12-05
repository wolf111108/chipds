#!/usr/bin/env bash
# Author: wolf111108
# EN: Self-contained nohup entry script: runs soft16 unit tests + controlled 10x256 Pblock
#     co-location 200 MHz route (including arm4_pblock_6cr_compact_pwropt) + gate-level SAIF power.
# 中文：适合 nohup 后台运行的一体化实验入口脚本（含公共库自检 + Pblock 布局布线 + 门级 SAIF 功耗对照）。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"
cd "$REPO_ROOT"

echo "=== [START] $(date '+%Y-%m-%d %H:%M:%S %z') on $(hostname) ==="

if [[ -n "${PYTHON:-}" ]]; then
    PYTHON_BIN="$PYTHON"
elif [[ -x "$HOME/.conda/envs/chipds/bin/python3" ]] && "$HOME/.conda/envs/chipds/bin/python3" -c "import numpy" >/dev/null 2>&1; then
    PYTHON_BIN="$HOME/.conda/envs/chipds/bin/python3"
else
    PYTHON_BIN="python3"
fi
echo "[ENV] Using Python: $PYTHON_BIN"

if ! command -v vcs >/dev/null 2>&1; then
    if [[ -d /NAS/cad ]] && [[ -f /usr/share/Modules/init/bash ]]; then
        source /usr/share/Modules/init/bash
        module load synopsys/vcs/P-2019.06-SP2-9 < /dev/null
    else
        echo "ERROR: vcs is not accessible in current environment" >&2
        exit 127
    fi
fi

if [[ -z "${XILINX_VIVADO:-}" ]]; then
    if [[ -f "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh" ]]; then
        source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh" < /dev/null
    else
        echo "ERROR: XILINX_VIVADO is not accessible in current environment" >&2
        exit 127
    fi
fi
echo "[ENV] vcs=$(command -v vcs), vivado=$XILINX_VIVADO/bin/vivado"

SHM_BASE=/dev/shm
if [[ ! -d "$SHM_BASE" ]]; then SHM_BASE=/tmp; fi
RUN_TMP="$(mktemp -d "$SHM_BASE/chipds_pblock_exp.XXXXXX")"
cleanup() {
    rm -rf "$RUN_TMP"
}
trap cleanup EXIT INT TERM
export TMPDIR="$RUN_TMP"

echo "=== [PRE-CHECK] Running v2/sim/soft16 unit test suite ==="
"$PYTHON_BIN" -m unittest discover -s "$REPO_ROOT/v2/sim/soft16" -p "test_*.py" -v

echo "=== [RUN] Launching Pblock route + full-SAIF gate power experiment ==="
"$PYTHON_BIN" "$SCRIPT_DIR/run_experiment.py" "$@"

echo "=== [DONE] $(date '+%Y-%m-%d %H:%M:%S %z') ==="
