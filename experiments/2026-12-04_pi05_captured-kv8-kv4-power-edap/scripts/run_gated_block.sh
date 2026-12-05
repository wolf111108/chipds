#!/usr/bin/env bash
set -eo pipefail
scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
python_bin=${PYTHON:-python3}
if [[ -z ${PYTHON:-} && -x "$HOME/.conda/envs/chipds/bin/python3" ]]; then
    python_bin="$HOME/.conda/envs/chipds/bin/python3"
fi
if [[ "${1:-}" != --help && "${1:-}" != -h ]]; then
    if ! command -v vcs >/dev/null && [[ -f /usr/share/Modules/init/bash && -d /NAS/cad ]]; then
        source /usr/share/Modules/init/bash
        module load synopsys/vcs/P-2019.06-SP2-9 </dev/null
    fi
    if [[ -z ${XILINX_VIVADO:-} && -f "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh" ]]; then
        source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh" </dev/null
    fi
fi
exec "$python_bin" "$scripts/run_gated_block.py" "$@"
