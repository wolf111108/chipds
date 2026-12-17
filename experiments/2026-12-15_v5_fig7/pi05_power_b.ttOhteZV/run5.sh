#!/usr/bin/env bash
set -eo pipefail
echo $$ >pid.txt
echo $$ >"$1"
trap 'rc=$?; echo "$rc" >exit_code.txt; date >finished.txt; if ((rc)); then echo "failed at $(cat stage.txt)" >>stage.txt; fi' EXIT
echo preflight >stage.txt
date >started.txt
hostname >>started.txt
source ./env.sh
S=$M/example_design/sim
git -C "$root" rev-parse HEAD >>started.txt
sha256sum --quiet -c "$D/input.sha256"
(cd "$D/prepared_rtl"; sha256sum --quiet -c prepared.sha256)
(cd "$REF"; sha256sum --quiet -c fixture.sha256)
sed -n '2p;5p;6p' "$REF/design.sha256"|sha256sum -c -
sha256sum "$D/routed.dcp" "$gate" "$S/wiredly.v" "$base/ddr3_model_parameters.vh" full.v mixed.v ddr_block.sv ddr_taps.svh io_tb.sv jobs.json inputs/* */{input.mem,gold.mem} >design.sha256
tar czf simulation_scripts.tar.gz scripts env.sh run5.sh export.tcl
sha256sum scripts/*.{py,tcl,svh,cpp} merge run5.sh env.sh simulation_scripts.tar.gz >scripts.sha256
df -h /dev/shm "$out" >disk_start.txt
export WORK=$(mktemp -d /dev/shm/v5_block.XXXXXXXX)
echo "$WORK" >work.txt
echo compile >stage.txt
(
  cd "$WORK"
  timeout 2400 vcs -full64 -sverilog -timescale=1ns/1ps -j4 -top glbl \
    "$X"/../../secureip/{phy_control,phaser_in,phaser_out,in_fifo,out_fifo,iserdese2,oserdese2}/*.vp \
    -y "$X/unisims" -y "$X/unimacro" -y "$X/retarget" +libext+.v \
    -top sim_tb_top +define+x4Gb+sg107E+x8 +incdir+"$base" +incdir+"$SRC" +incdir+"$out" \
    "$S/wiredly.v" "$out/ddr_block.sv" "$gate" "$out/mixed.v" "$out/io_tb.sv"
) >compile.log 2>&1
test -x "$WORK/simv"
sha256sum "$WORK/simv" >simulator.sha256
python3 -u "$SRC/run5.py" >batch.log 2>&1
sha256sum --quiet -c scripts.sha256
sha256sum --quiet -c design.sha256
