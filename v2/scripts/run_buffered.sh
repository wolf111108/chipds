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
run_tb() {
    local source=$1
    local top
    top=$(basename "$source" .sv)
    if [[ $sim == iverilog ]]; then
        iverilog -g2012 -s "$top" "${defines[@]}" -o "$work/test.vvp" -f v2/rtl/files.f "$source"
        vvp "$work/test.vvp"
    else
        verilator --binary --timing -Wno-fatal -j 2 --top-module "$top" \
            --Mdir "$work/$top" "${defines[@]}" -f v2/rtl/files.f "$source" >"$work/build.log" 2>&1 || {
            cat "$work/build.log" >&2
            exit 1
        }
        "$work/$top/V$top"
    fi
}
if [[ $profile == small ]]; then run_tb v2/sim/unit/tb_v2_shared_stripe_ram.sv; fi
run_tb v2/sim/quick/tb_v2_buffered_gemm.sv
