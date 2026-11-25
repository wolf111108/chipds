#!/usr/bin/env bash
# Run inside a single bandwidth/mode directory after its RTL scoreboard passed.
set -euo pipefail
dcp=$1 out=$2 k=$3 rate=$4 start=$5 end=$6
shift 6
here=$(cd "$(dirname "$0")" && pwd)
cp metrics.txt rtl_metrics.txt
rm metrics.txt
xvlog "$out/core.v" "${XILINX_VIVADO:?source Vivado settings64.sh}/data/verilog/src/glbl.v"
extra=()
scope=/tb_bw/core
if [[ -n "${BW_REGISTERED_POWER:-}" ]]; then
    extra=(-i "$out" -d BW_REGISTERED_FIXTURE)
    scope=/tb_bw/core/u_dut
fi
xvlog --sv "${extra[@]}" -d "SOFT_LANES=${SOFT_LANES:-32}" -d BW_NETLIST -d "BW_K=$k" -d "RATE=$((rate*5))" \
    "${BW_TESTBENCH:-$here/tb_bw.sv}"
xelab -debug all -L unisims_ver -L unimacro_ver -L secureip work.tb_bw work.glbl -s bw_gate
cat > activity.tcl <<TCL
run $((5*start)) ns
open_saif core.saif
log_saif [get_objects -r $scope/*]
run $((5*(end-start))) ns
close_saif
run all
quit
TCL
plus=()
for arg in "$@"; do plus+=(-testplusarg "${arg#+}"); done
xsim bw_gate -tclbatch activity.tcl "${plus[@]}" | tee gate.log
grep -q BW_PASS gate.log
cmp rtl_metrics.txt metrics.txt
vivado -mode batch -source "${BW_REGISTERED_POWER:-$here/power.tcl}" -tclargs report "$dcp"
