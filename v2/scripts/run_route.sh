#!/usr/bin/env bash
# Author: wolf111108
# EN: Route one standalone VC709 core profile in a fresh output directory.
# 中文：在独立输出目录中完成一组 VC709 矩阵核心配置的布局布线。
set -euo pipefail
v2_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
mode=core
row32=0
acc_column_placement=0
usage() {
    echo "Usage: bash v2/scripts/run_route.sh [--buffered | --buffered-registered | --resident-registered | --soft16-plane] [--row32 [--acc-column-placement]] [out_dir [P [C [K_MAX [period_ns]]]]]"
}
while [[ ${1:-} == --* ]]; do
    case $1 in
        --soft16-plane)
            if [[ $mode != core ]]; then usage >&2; exit 2; fi
            mode=soft16; row32=1 ;;
        --resident-registered)
            if [[ $mode != core ]]; then usage >&2; exit 2; fi
            mode=resident; row32=1; acc_column_placement=1 ;;
        --buffered|--buffered-registered)
            if [[ $mode != core ]]; then usage >&2; exit 2; fi
            if [[ $1 == --buffered ]]; then mode=buffered; else mode=registered; fi ;;
        --row32) row32=1 ;;
        --acc-column-placement) acc_column_placement=1 ;;
        --help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done
if (( acc_column_placement && !row32 )) || [[ $mode == soft16 && $acc_column_placement == 1 ]]; then
    echo "--acc-column-placement requires --row32" >&2
    exit 2
fi
if [[ $# -gt 5 ]]; then usage >&2; exit 2; fi
if [[ $mode == core && $row32 == 0 ]]; then
    p=${2:-2}
    c=${3:-16}
    k=${4:-64}
else
    p=${2:-8}
    c=${3:-256}
    k=${4:-768}
fi
case $mode in
    core) profile=v2_route; top_arg=(v2_gemm_core) ;;
    buffered) profile=v2_buffered_route; top_arg=(v2_buffered_gemm) ;;
    soft16) profile=v2_soft16_plane_route; top_arg=(v2_resident_registered) ;;
    resident) profile=v2_resident_registered_route; top_arg=(v2_resident_registered) ;;
    registered) profile=v2_buffered_registered_route; top_arg=(v2_buffered_registered) ;;
esac
if (( row32 )); then
    profile=${profile}_row32
    top_arg+=(32)
    if [[ $mode == soft16 ]]; then top_arg+=(soft16); fi
    if (( acc_column_placement )); then
        profile=${profile}_acc_columns
        top_arg+=(columns)
    fi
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
