lassign $argv operation checkpoint dest
open_checkpoint $checkpoint
if {[llength [get_ports -quiet sys_clk_p]] != 1 || [llength [get_cells -quiet u_dut]] != 1} {
    error "Expected the registered VC709 checkpoint with u_dut"
}
set clock [get_clocks core_clk]
if {[llength $clock] != 1 || abs([get_property PERIOD $clock]-5.0)>0.001} {error "Expected 200 MHz"}
if {$operation eq "export"} {
    foreach type {min max} {
        set path [get_timing_paths -delay_type $type -max_paths 1]
        if {[llength $path]!=1 || [get_property SLACK $path]<0} {error "Timing failed ($type)"}
    }
    report_route_status -file [file join $dest route_status.rpt]
    report_timing_summary -file [file join $dest timing.rpt]
    write_verilog -mode funcsim -force [file join $dest core.v]
} elseif {$operation eq "report"} {
    # Leave u_dut in the path after stripping the two simulation-only levels.
    read_saif -strip_path tb_bw/core -out_file saif_match.rpt core.saif
    set report [report_power -hier power -return_string]
    set f [open power.rpt w]
    puts $f $report
    close $f
    if {![regexp -nocase {Design Nets Matched\s*\|\s*([1-9][0-9,]*)} $report]} {
        error "Missing matched SAIF nets: inspect power.rpt and saif_match.rpt"
    }
    if {![regexp -line {^\s*\|\s*u_dut(?:\s+\([^|]*\))?\s*\|\s*([0-9.]+)\s*\|} $report _ watts] || $watts<=0} {
        error "Missing u_dut hierarchy watts in power.rpt"
    }
    set f [open dynamic_w.txt w]
    puts $f $watts
    close $f
} else {error "Unknown operation $operation"}
