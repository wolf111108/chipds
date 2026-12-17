#!/usr/bin/env bash
# Run in a fresh output directory. Arguments: FAST diagnostic directory, routed-core simulation directory.
set -eo pipefail
out=$PWD
trap 'rc=$?; echo "$rc" >exit_code.txt; date >finished.txt; if ((rc)); then echo "failed at $(cat stage.txt)" >>stage.txt; fi' EXIT
date > started.txt
echo setup > stage.txt
source "$(dirname "$0")/env.sh"
fast=${1:?FAST directory}
base=${2:?routed-core simulation directory}
gate=$fast/mig_for_v41.v
S=$M/example_design/sim
mkdir baseline annotated
work=$(mktemp -d /dev/shm/v41_io.XXXXXXXX)
echo "$work" >work.txt
echo "70b4c70a99a48a38ebad23ce7dfcd465d62325a1ffccdab2e76772c1c6373614  $D/routed.dcp
6c7c66d60cf41e0c24c237c76a2f4ff700ad5a8ab3201272bed5f437f2b74456  $gate" | sha256sum -c -
cp "$fast"/v41/{input.mem,gold.mem,args} .
python3 "$SRC/ddr_io.py" prepare "$fast/../tb_cal.sv" "$gate"
sha256sum "$D/routed.dcp" "$gate" "$base"/{mixed.v,ddr.sv,ddr3_model_parameters.vh} "$S/wiredly.v" \
  "$SRC"/{ddr_*,run_ddr_io.sh,env.sh,measure.py,power.tcl} io_tb.sv ddr_taps.svh input.mem gold.mem args >inputs.sha256
echo compile >stage.txt
(
  cd "$work"
  timeout 900 vcs -full64 -sverilog -timescale=1ns/1ps -j4 -top glbl \
    "$X"/../../secureip/{phy_control,phaser_in,phaser_out,in_fifo,out_fifo,iserdese2,oserdese2}/*.vp \
    -y "$X/unisims" -y "$X/unimacro" -y "$X/retarget" +libext+.v \
    -top sim_tb_top +define+x4Gb+sg107E+x8 +incdir+"$base" +incdir+"$SRC" +incdir+"$out" \
    "$S/wiredly.v" "$base/ddr.sv" "$gate" "$base/mixed.v" "$out/io_tb.sv"
) >compile.log 2>&1
echo simulation >stage.txt
read -ra flags <args
timeout 2300 "$work/simv" "${flags[@]}" "+saif=$work/smoke.saif" >vcs.log 2>&1
grep -q '^CALIBRATED ' vcs.log
grep -q '^V41_MIX_PASS 349 16 35 40' vcs.log
if grep -Eq 'Fatal:|ERROR:|Error-\[' vcs.log; then exit 1; fi
cmp axi_windows.csv "$fast/v41/axi_windows.csv"
echo check_pads >stage.txt
gzip -1c "$work/smoke.saif" >smoke.saif.gz
sha256sum "$work/smoke.saif" >saif.sha256
python3 "$SRC/ddr_io.py" export ddr.events "$work/smoke.saif"
echo baseline >stage.txt
timeout 1800 vivado -mode batch -source "$SRC/ddr_power.tcl" -tclargs "$D/routed.dcp" "$work/smoke.saif" >power.log 2>&1
grep -q '^DDR_POWER_COMPLETE ' power.log
if grep -q '^ERROR:' power.log; then exit 1; fi
echo audit >stage.txt
python3 "$SRC/ddr_compare.py" "$work" >comparison.log 2>&1
sha256sum compile.log vcs.log power.log ddr.events ddr_activity.csv ddr_rates.txt ddr_check.json smoke.saif.gz \
  {baseline,annotated}/{power.rpt,ports.rpt,activity.rpt.gz,result.json,coverage.json} pin_audit.csv comparison.csv >reports.sha256
echo complete >stage.txt
