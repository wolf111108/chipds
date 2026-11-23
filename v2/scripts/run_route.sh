#!/usr/bin/env bash
# Author: wolf111108
# EN: Route one standalone VC709 core profile in a fresh output directory.
# 中文：在独立输出目录中完成一组 VC709 矩阵核心配置的布局布线。
set -euo pipefail
v2_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
if [[ ${1:-} == --help || $# -gt 5 ]]; then
    echo "Usage: bash v2/scripts/run_route.sh [out_dir [P [C [K_MAX [period_ns]]]]]"
    if [[ ${1:-} == --help ]]; then exit 0; fi
    exit 2
fi
p=${2:-2}
c=${3:-16}
k=${4:-64}
period=${5:-5.000}
out=${1:-"$v2_dir/../build/v2_route_p${p}_c${c}_k${k}_$(date +%Y%m%d_%H%M%S)"}
mkdir -p "$out"
if [[ -e "$out/stage.txt" || -e "$out/vivado.log" ]]; then
    echo "Existing run in $out. Select a fresh output directory to preserve its reports." >&2
    exit 2
fi
cd "$out"
exec "${VIVADO:-vivado}" -mode batch -source "$v2_dir/impl/route.tcl" -tclargs "$p" "$c" "$k" "$period"
