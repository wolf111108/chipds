lassign $argv operation checkpoint dest
open_checkpoint $checkpoint
if {[get_property NAME [current_design]] ni {v2_gemm_core checkpoint_v2_gemm_core_routed}} {
    error "Expected a core-only v2_gemm_core routed checkpoint"
}
set clk [get_clocks -of_objects [get_ports clk]]
if {[llength $clk] != 1 || abs([get_property PERIOD $clk] - 5.0) > 0.001} {
    error "Expected a 5 ns core clock"
}
if {$operation eq "export"} {
    report_route_status -file [file join $dest route_status.rpt]
    report_timing_summary -file [file join $dest timing.rpt]
    write_verilog -mode funcsim -force [file join $dest core.v]
} elseif {$operation eq "report"} {
    read_saif -strip_path tb_bw/core -out_file saif_match.rpt core.saif
    if {[llength [info commands report_switching_activity]]} {report_switching_activity -file switching.rpt}
    set report [report_power -return_string]
    set f [open power.rpt w]
    puts $f $report
    close $f
    if {![regexp {\|\s*Dynamic\s*\(W\)\s*\|\s*([0-9.]+)} $report _ watts] || $watts <= 0} {
        error "No positive dynamic power value in report"
    }
    set f [open dynamic_w.txt w]
    puts $f $watts
    close $f
} else {
    error "Unknown operation $operation"
}
