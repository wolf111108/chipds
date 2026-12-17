# OOC 200 MHz Place & Route for v3_gemm_core on VC709 (xc7vx690tffg1761-2)
# Usage: vivado -mode batch -source route_v3_ooc.tcl -tclargs <serial|snapshot_rzg> <out_dir>
if {[llength $argv] < 2} {
    error "Usage: route_v3_ooc.tcl <serial|snapshot_rzg> <out_dir>"
}
set mode [lindex $argv 0]
set out  [file normalize [lindex $argv 1]]
set repo [file normalize [file join [file dirname [info script]] ../..]]
file mkdir $out

set_param general.maxThreads 8

set defs [list V2_SOFT16_PLANE]
if {$mode eq "snapshot_rzg"} {
    lappend defs V2_ACC_SNAPSHOT V2_ROW_ZERO_GATE
} elseif {$mode ne "serial"} {
    error "Unknown mode: $mode (expected serial or snapshot_rzg)"
}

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

set synth_cmd [list synth_design -top v3_gemm_core -part xc7vx690tffg1761-2 -mode out_of_context]
foreach d $defs {
    lappend synth_cmd -verilog_define $d
}
eval $synth_cmd

create_clock -name clk -period 5.000 [get_ports clk]
set_clock_uncertainty -setup 0.200 [get_clocks clk]

opt_design
place_design
phys_opt_design
route_design

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
puts "POST_ROUTE_WNS_1=$wns POST_ROUTE_WHS_1=$whs"
if {$wns < 0.0 || $whs < 0.0} {
    if {$whs < 0.0} {
        phys_opt_design -directive ExploreWithHoldFix
    } else {
        phys_opt_design -directive AggressiveExplore
    }
    route_design -directive Explore
    set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
    set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
    puts "POST_ROUTE_WNS_2=$wns POST_ROUTE_WHS_2=$whs"
}

write_checkpoint -force $out/v3_gemm_core_routed.dcp
write_verilog -mode funcsim -force $out/v3_gemm_core_funcsim.v
report_utilization -file $out/routed_util.rpt
report_utilization -hierarchical -hierarchical_depth 2 -file $out/routed_hierarchy.rpt
report_timing_summary -delay_type min_max -file $out/routed_timing.rpt
report_route_status -file $out/routed_status.rpt
puts "V3_ROUTE_DONE mode=$mode wns=$wns"
