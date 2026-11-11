#!/usr/bin/env bash
# Run from any directory after sourcing Vivado settings64.sh.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
period=${1:-5.0}
part=xc7vx690tffg1761-2
command -v vivado >/dev/null || { echo 'Source Vivado settings64.sh first.' >&2; exit 2; }
command -v iverilog >/dev/null || { echo 'Install Icarus Verilog for functional tests.' >&2; exit 2; }
python3 "$here/test_compare_results.py"
for bench in tb_packing tb_expanded tb_dual_4x2; do
    bash "$here/run_sim.sh" behavioral "$bench"
done
out="$here/out/${part}_${period}ns_route/table"
mkdir -p "$out"
vivado -mode batch -source "$here/run_dse.tcl" \
    -tclargs table "$period" route "$part" 2>&1 | tee "$out/vivado.log"
python3 "$here/compare_results.py" "$out/summary.csv" \
    --format matrix --require-complete --output "$out/comparison_table.md"
vivado -mode batch -source "$here/run_power.tcl" \
    -tclargs "$out" 2>&1 | tee "$out/vivado_power.log"
cat "$out/comparison_table.md"
