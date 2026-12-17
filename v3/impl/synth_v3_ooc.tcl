# Fast OOC synthesis of v3_gemm_core on VC709 (xc7vx690tffg1761-2, 200 MHz)
# to measure exact hierarchical resource utilization vs v2 D3.
set repo [file normalize [file join [file dirname [info script]] ../..]]
set out  [file normalize [file join $repo outputs/v3_synth]]
file mkdir $out

read_verilog -sv [list \
    $repo/v2/rtl/mm_tile_ram.sv \
    $repo/v2/rtl/v2_pe_dsp.sv \
    $repo/v2/rtl/v2_pe_acc.sv \
    $repo/v2/rtl/v2_drain_enable_ff.sv \
    $repo/v3/rtl/v3_weight_ram_paged.sv \
    $repo/v3/rtl/v3_tile_frontend.sv \
    $repo/v3/rtl/v3_pe_cluster.sv \
    $repo/v3/rtl/v3_pe_array.sv \
    $repo/v3/rtl/v3_row_drain.sv \
    $repo/v3/rtl/v3_psum_accum_requant.sv \
    $repo/v3/rtl/v3_int8_out_buf_softmax.sv \
    $repo/v3/rtl/v3_gemm_core.sv \
]

synth_design -top v3_gemm_core -part xc7vx690tffg1761-2 -mode out_of_context \
    -verilog_define V2_SOFT16_PLANE \
    -verilog_define V2_ACC_SNAPSHOT \
    -verilog_define V2_ROW_ZERO_GATE

create_clock -name clk -period 5.000 [get_ports clk]
report_utilization -file $out/synth_utilization.rpt
report_utilization -hierarchical -hierarchical_depth 2 -file $out/synth_hierarchy.rpt
report_timing_summary -file $out/synth_timing.rpt
report_timing -max_paths 20 -sort_by slack -file $out/synth_top20_paths.rpt
puts "V3_SYNTH_DONE"
