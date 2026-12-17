#!/usr/bin/env bash
set -eo pipefail
out=$1
root=$2
scripts=$(cd "$(dirname "$0")" && pwd)
cd "$out"
if test -e stage.txt; then echo "Requires unused run directory"; exit 2; fi
trap 'rc=$?; echo "$rc" >exit_code.txt; date >finished.txt; if ((rc)); then echo "failed at $(cat stage.txt)" >>stage.txt; fi' EXIT
echo preflight >stage.txt
date >started.txt
hostname >>started.txt
source "$root/v4.1/sim/pi05_power/env.sh"
export SRC=$scripts
export PYTHONPATH="$SRC${PYTHONPATH:+:$PYTHONPATH}"
export LC_ALL=C
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 MKL_NUM_THREADS=1
base=$ROOT/v4.1/build/pi05_wlast.ACafPI8d
ref=$ROOT/v4.1/build/pi05_ddr_io.NptUHKKR
fast=$ref/inputs/FAST
gate=$fast/mig_for_v41.v
S=$M/example_design/sim
git -C "$root" rev-parse HEAD >>started.txt
head -n6 "$ref/inputs.sha256" > design.sha256
sha256sum -c design.sha256
(cd "$ref"; sha256sum -c source.sha256)
cmp "$D/prepared_rtl/prepared.sha256" "$ROOT/v4.1/evidence/timing01/prepared.sha256"
(cd "$D/prepared_rtl" && sha256sum --quiet -c prepared.sha256)
df -h /dev/shm "$out" > disk_start.txt
tar -czf simulation_scripts.tar.gz -C "$SRC" launch.sh batch.py fixture.py stream.py prepare_block.py ddr_io.py ddr_io.svh ddr_compare.py measure.py power.tcl ddr_power.tcl vectors.py
sha256sum "$SRC"/*.{py,sh,tcl,svh} "$ref/inputs/tb_cal.sv" "$ROOT/v4.1/sim/pi05_power/env.sh" simulation_scripts.tar.gz > scripts.sha256
echo vectors >stage.txt
python3 "$SRC/vectors.py" >vectors.log
cmp jobs.json "$base/jobs.json"
sha256sum -c --quiet "$ROOT/v4.1/build/pi05_mix.TOin76b0/vectors.sha256"
sha256sum */{input.mem,gold.mem,args} jobs.json > vectors.sha256
python3 "$SRC/fixture.py" "$fast" "$base"
cmp ddr_taps.svh "$ref/ddr_taps.svh"
sha256sum io_tb.sv ddr_block.sv ddr_taps.svh >fixture.sha256
export WORK=$(mktemp -d /dev/shm/v41_block.XXXXXXXX)
echo "$WORK" >work.txt
echo compile >stage.txt
(
  cd "$WORK"
  timeout 1200 vcs -full64 -sverilog -timescale=1ns/1ps -j4 -top glbl \
    "$X"/../../secureip/{phy_control,phaser_in,phaser_out,in_fifo,out_fifo,iserdese2,oserdese2}/*.vp \
    -y "$X/unisims" -y "$X/unimacro" -y "$X/retarget" +libext+.v \
    -top sim_tb_top +define+x4Gb+sg107E+x8 +incdir+"$base" +incdir+"$SRC" +incdir+"$out" \
    "$S/wiredly.v" "$out/ddr_block.sv" "$gate" "$base/mixed.v" "$out/io_tb.sv"
) >compile.log 2>&1
test -x "$WORK/simv"
sha256sum "$WORK/simv" >simulator.sha256
python3 -u "$SRC/batch.py" > batch.log 2>&1
sha256sum --quiet -c scripts.sha256
sha256sum --quiet -c design.sha256
sha256sum --quiet -c vectors.sha256
sha256sum metrics.csv operator_energy.csv block_summary.json */{vcs.log,axi_windows.csv,cycles.json,result.json} \
  */*/{dut.saif.gz,pin_audit.csv,ddr_activity.csv,ddr_check.json,power.log,comparison.csv} \
  */*/{baseline,annotated}/{power.rpt,ports.rpt,activity.rpt.gz,coverage.json,result.json} >reports.sha256
df -h /dev/shm "$out" >disk_end.txt
echo complete >stage.txt
