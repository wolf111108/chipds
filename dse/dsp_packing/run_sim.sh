#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
mode=${1:-behavioral}
bench=${2:-tb_expanded}
if [[ "$mode" != behavioral && "$mode" != unisim ]] ||
   [[ "$bench" != tb_packing && "$bench" != tb_expanded && "$bench" != tb_dual_4x2 ]]; then
    echo 'Usage: bash run_sim.sh [behavioral|unisim] [tb_expanded|tb_packing|tb_dual_4x2]' >&2
    exit 2
fi
out="$here/out/sim_${mode}_${bench}"
mkdir -p "$out"
args=(-g2012 -s "$bench" -o "$out/sim.vvp")
if [[ "$mode" == behavioral ]]; then
    args+=(-DDSE_BEHAVIORAL)
else
    # Pinned official sources are also recorded in tests/dsp/vendor_sources.json.
    : "${UNISIM_DIR:?Set UNISIM_DIR to a directory containing DSP48E1.v and glbl.v}"
    args+=(-s glbl "$UNISIM_DIR/glbl.v" "$UNISIM_DIR/DSP48E1.v")
fi
iverilog "${args[@]}" "$here"/dsp/*.sv "$here"/*.sv > "$out/compile.log" 2>&1
vvp "$out/sim.vvp" | tee "$out/simulation.log"
