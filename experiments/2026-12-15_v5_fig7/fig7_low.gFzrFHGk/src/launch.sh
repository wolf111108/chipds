#!/usr/bin/env bash
set -eo pipefail
umask 077
if [[ -n "$1" ]]; then echo $$ > "$1"; fi
echo $$ >pid.txt
trap 'rc=$?; echo "$rc" > exit_code.txt; date > finished.txt' EXIT
date > started.txt
hostname >> started.txt
source src/common.sh
test ! -e work.txt
df -h /dev/shm "$OUT" > disk_start.txt
test "$(df -B1 /dev/shm --output=avail | tail -1)" -gt 34359738368
export WORK=$(mktemp -d /dev/shm/v5_fig7.XXXXXXXX)
echo "$WORK" > work.txt
if [[ ! -d baseline ]]; then python3 "$F/prepare.py"; fi
sha256sum "$D"/prepared_rtl/*.{sv,v} >rtl.sha256
(cd "$D3/prepared_rtl"; sha256sum -c --quiet prepared.sha256)
(cd "$OLD"; sha256sum -c --quiet design.sha256; sha256sum -c --quiet scripts.sha256)
sha256sum "$F"/*.{sh,py,patch,sv} "$D"/{board.sv,build.tcl,export.py} throughput.sv >experiment.sha256
echo vectors >stage.txt
python3 "$F/vectors.py" >vectors.log 2>&1
sha256sum data/*/* tasks.json >vectors.sha256
echo running >stage.txt
compile() (
    set -e
    local kind=$1 variant=$2
    local rtl=$D/prepared_rtl
    local defs=(+define+BG_PE_BEHAVIORAL)
    if [[ $variant == 3 ]]; then
        rtl=$D3/prepared_rtl
        defs+=(+define+V2_ACC_SNAPSHOT +define+V2_ROW_ZERO_GATE)
    fi
    mkdir "$WORK/$kind$variant"
    cd "$WORK/$kind$variant"
    if [[ $kind == core ]]; then
        vcs -licqueue -full64 -sverilog -timescale=1ns/1ps -top tb_v5_sweep "${defs[@]}" -f "$rtl/files.f" "$F/tb.sv"
    else
        local files=("$X/glbl.v" "${defs[@]}" -f "$rtl/files.f" "$rtl/v5_vc709.sv" "$OUT/throughput.sv")
        if [[ $kind == gate ]]; then files=("$D/mixed.v" "$D/board.sv"); fi
        vcs -licqueue -full64 -sverilog -timescale=1ns/1ps -j4 -top glbl \
          "$X"/../../secureip/{phy_control,phaser_in,phaser_out,in_fifo,out_fifo,iserdese2,oserdese2}/*.vp \
          -y "$X/unisims" -y "$X/unimacro" -y "$X/retarget" +libext+.v \
          -top sim_tb_top +define+x4Gb+sg107E+x8 +incdir+"$base" +incdir+"$SRC" +incdir+"$OLD" \
          "$M/example_design/sim/wiredly.v" "$OLD/ddr_block.sv" "$gate" "${files[@]}"
    fi
    test -x simv
)
sweep() (
    set -e
    trap 'echo $? > "$OUT/$1.exit"' EXIT
    for variant in 12 3; do compile "$1" "$variant" >"$1$variant.compile.log" 2>&1; done
    python3 -u "$F/measure_fig.py" "$1" >"$1.log" 2>&1
)
physical() (
    set -e
    trap 'echo $? > "$OUT/gate.exit"' EXIT
    cd "$D"
    vivado -mode batch -source build.tcl -tclargs ExtraTimingOpt >driver.log 2>&1
    grep -qx completed stage.txt
    vivado -mode batch -source "$OLD/export.tcl" -tclargs "$D/routed.dcp" >export.log 2>&1
    python3 export.py
    sha256sum routed.dcp full.v mixed.v >gate.sha256
    cd "$OUT"
    compile gate 12 >gate12.compile.log 2>&1
    python3 -u "$F/measure_fig.py" gate >gate.log 2>&1
    "$HOME/.conda/envs/chipds/bin/python3" "$F/plot.py" board >board_plot.log 2>&1
)
physical & route=$!
sweep core & corepid=$!
sweep mig & migpid=$!
status=0
wait "$corepid" || status=1
wait "$migpid" || status=1
if [[ $status == 0 ]]; then
    "$HOME/.conda/envs/chipds/bin/python3" "$F/plot.py" core >core_plot.log 2>&1 || status=1
fi
wait "$route" || status=1
sha256sum --quiet -c vectors.sha256
sha256sum --quiet -c experiment.sha256
if [[ $status == 0 ]]; then echo complete >stage.txt; else echo incomplete >stage.txt; fi
exit "$status"
