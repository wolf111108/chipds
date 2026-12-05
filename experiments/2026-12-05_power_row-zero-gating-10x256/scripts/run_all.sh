#!/usr/bin/env bash
# Author: wolf111108
# EN: Self-contained entry script for 2026-12-05_power_row-zero-gating-10x256:
#     1) Python unit tests, 2) VCS RTL functional/cycle equivalence check,
#     3) Vivado 200 MHz route (rzg_unconstrained & rzg_pblock_6cr) + 9 full-SAIF gate power runs.
# 中文：行对级/单行级零值操作数隔离（V2_ROW_ZERO_GATE）一体化实验入口脚本（兼容 nohup）。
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
        export PAGER=cat
        source /usr/share/Modules/init/bash < /dev/null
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
RUN_TMP="$(mktemp -d "$SHM_BASE/chipds_rzg_exp.XXXXXX")"
cleanup() {
    rm -rf "$RUN_TMP"
}
trap cleanup EXIT INT TERM
export TMPDIR="$RUN_TMP"

echo "=== [PRE-CHECK 1/2] Running v2/sim/soft16 Python unit test suite ==="
"$PYTHON_BIN" -m unittest discover -s "$REPO_ROOT/v2/sim/soft16" -p "test_*.py" -v

echo "=== [PRE-CHECK 2/2] Running V2_ROW_ZERO_GATE VCS RTL equivalence & stall checks ==="
"$PYTHON_BIN" "$SCRIPT_DIR/verify_rtl_equivalence.py"

if [[ "${VERIFY_RTL_ONLY:-0}" == "1" ]]; then
    echo "=== [DONE VERIFY_RTL_ONLY] $(date '+%Y-%m-%d %H:%M:%S %z') ==="
    exit 0
fi

echo "=== [RUN] Launching 200 MHz route + 9 full-SAIF gate power runs ==="
"$PYTHON_BIN" "$SCRIPT_DIR/run_experiment.py" "$@"

echo "=== [DONE] $(date '+%Y-%m-%d %H:%M:%S %z') ==="
