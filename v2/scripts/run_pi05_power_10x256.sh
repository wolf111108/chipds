#!/usr/bin/env bash
# Author: wolf111108
# EN: Run post-route 200 MHz gate-level SAIF power evaluation on the 10x256 pi05 block.
# 中文：在 10x256 板级 200 MHz 收敛网表上执行 pi05 整块门级 SAIF 能耗评估。
set -euo pipefail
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
exec "${PYTHON:-python3}" "$(dirname "$0")/../sim/soft16/pi05_power.py" "$@"
