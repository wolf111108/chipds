#!/usr/bin/env bash
# Author: wolf111108
# EN: Route one standalone VC709 core profile in a fresh output directory.
# 中文：在独立输出目录中完成一组 VC709 矩阵核心配置的布局布线。
set -euo pipefail
v2_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
mode=core
case ${1:-} in
    --buffered) mode=buffered; shift ;;
    --buffered-registered) mode=registered; shift ;;
esac
if [[ ${1:-} == --help || $# -gt 5 ]]; then
    echo "Usage: bash v2/scripts/run_route.sh [--buffered | --buffered-registered] [out_dir [P [C [K_MAX [period_ns]]]]]"
    if [[ ${1:-} == --help ]]; then exit 0; fi
    exit 2
fi
if [[ $mode != core ]]; then
    p=${2:-8}
    c=${3:-256}
    k=${4:-768}
    profile=v2_buffered_route
    top_arg=(v2_buffered_gemm)
    if [[ $mode == registered ]]; then
        profile=v2_buffered_registered_route
        top_arg=(v2_buffered_registered)
    fi
else
    p=${2:-2}
    c=${3:-16}
    k=${4:-64}
    profile=v2_route
    top_arg=()
fi
period=${5:-5.000}
out=${1:-"$v2_dir/../build/${profile}_p${p}_c${c}_k${k}_$(date +%Y%m%d_%H%M%S)"}
mkdir -p "$out"
if [[ -e "$out/stage.txt" || -e "$out/vivado.log" ]]; then
    echo "Existing run in $out. Select a fresh output directory to preserve its reports." >&2
    exit 2
fi
cd "$out"
exec "${VIVADO:-vivado}" -mode batch -source "$v2_dir/impl/route.tcl" -tclargs "$p" "$c" "$k" "$period" "${top_arg[@]}"
