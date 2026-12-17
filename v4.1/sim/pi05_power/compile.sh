#!/usr/bin/env bash
set -eo pipefail
source "$(dirname "$0")/env.sh"
python3 "$SRC/prepare.py"
U=$M/user_design/rtl
vcs -full64 -sverilog -timescale=1ns/1ps -j8 -top sim_tb_top -top glbl \
    +define+x4Gb+sg107E+x8 \
    "$X"/../../secureip/{phy_control,phaser_in,phaser_out,in_fifo,out_fifo,iserdese2,oserdese2}/*.vp \
    -y "$X/unisims" -y "$X/unimacro" -y "$X/retarget" +libext+.v \
    "$U"/{mig_j1,mig_j1_mig_sim}.v "$U"/*/*.v "$M/example_design/sim/wiredly.v" \
    ddr.sv mixed.v tb.sv -l compile.log
test -x ./simv
sha256sum full.v mixed.v tb.sv ddr.sv ddr3_model_parameters.vh simv > compiled.sha256
