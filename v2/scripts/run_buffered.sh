#!/usr/bin/env bash
# Exercise GEMM through the shared buffer. The full profile uses the VC709 geometry.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
profile=${1:-small}
sim=${2:-iverilog}
if [[ $# -gt 2 || ! $profile =~ ^(small|full)$ || ! $sim =~ ^(iverilog|verilator)$ ]]; then
    echo "Usage: bash v2/scripts/run_buffered.sh [small|full] [iverilog|verilator]" >&2
    exit 2
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$repo"
defines=(-DBG_PE_BEHAVIORAL)
if [[ $profile == full ]]; then defines+=(-DTB_FULL_BUFFER); fi
tb=v2/sim/quick/tb_v2_buffered_gemm.sv
if [[ $sim == iverilog ]]; then
    iverilog -g2012 -s tb_v2_buffered_gemm "${defines[@]}" -o "$work/test.vvp" -f v2/rtl/files.f "$tb"
    vvp "$work/test.vvp"
else
    verilator --binary --timing -Wno-fatal -j 2 --top-module tb_v2_buffered_gemm \
        --Mdir "$work/obj" "${defines[@]}" -f v2/rtl/files.f "$tb" >"$work/build.log" 2>&1 || {
        cat "$work/build.log" >&2
        exit 1
    }
    "$work/obj/Vtb_v2_buffered_gemm"
fi
