compile() (
    set -e
    local kind=$1 variant=$2
    local rtl=$D/prepared_rtl
    local defs=(+define+BG_PE_BEHAVIORAL)
    [[ $variant == 12 ]] || exit 2
    defs+=(+define+V2_ACC_SNAPSHOT +define+V2_ROW_ZERO_GATE)
    mkdir "$WORK/$kind$variant"
    cd "$WORK/$kind$variant"
    if [[ $kind == core ]]; then
        vcs -licqueue -full64 -sverilog -timescale=1ns/1ps -top tb_v5_sweep "${defs[@]}" -f "$rtl/files.f" "$F/tb.sv"
    else
        local files=("$X/glbl.v" "${defs[@]}" -f "$rtl/files.f" "$rtl/v5_vc709.sv" "$OUT/throughput.sv")
        if [[ $kind == gate ]]; then files=("$D/mixed.v" "$D/board.sv"); fi
        vcs -licqueue -full64 -sverilog -timescale=1ns/1ps -j2 -top glbl \
          "$X"/../../secureip/{phy_control,phaser_in,phaser_out,in_fifo,out_fifo,iserdese2,oserdese2}/*.vp \
          -y "$X/unisims" -y "$X/unimacro" -y "$X/retarget" +libext+.v \
          -top sim_tb_top +define+x4Gb+sg107E+x8 +incdir+"$base" +incdir+"$SRC" +incdir+"$OLD" \
          "$M/example_design/sim/wiredly.v" "$OLD/ddr_block.sv" "$gate" "${files[@]}"
    fi
    test -x simv
)
