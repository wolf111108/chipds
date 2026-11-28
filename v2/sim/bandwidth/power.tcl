lassign $argv operation checkpoint dest
open_checkpoint $checkpoint
if {[get_property TOP [current_design]] ne "v2_gemm_core"} {
    error "Expected a core-only v2_gemm_core routed checkpoint"
}
set clk [get_clocks -of_objects [get_ports clk]]
if {[llength $clk] != 1 || abs([get_property PERIOD $clk] - 5.0) > 0.001} {
    error "Expected a 5 ns core clock"
}
if {$operation eq "export"} {
    foreach type {max min} {
        set path [get_timing_paths -delay_type $type -max_paths 1]
        if {[llength $path] != 1 || [get_property SLACK $path] < 0} {
            error "Checkpoint fails $type timing"
        }
    }
    report_route_status -file [file join $dest route_status.rpt]
    report_timing_summary -file [file join $dest timing.rpt]
    write_verilog -mode funcsim -force [file join $dest core.v]
} elseif {$operation eq "report"} {
    # The unmatched-net listing grows with the design, not with the activity, and
    # reaches several gigabytes on a full core. It is only needed when diagnosing
    # a failed annotation, so it is written on request rather than every run.
    set saif_args [list -strip_path tb_bw/core]
    if {[info exists ::env(BW_SAIF_MATCH)] && $::env(BW_SAIF_MATCH) ne ""} {
        lappend saif_args -out_file $::env(BW_SAIF_MATCH)
    }
    eval read_saif $saif_args core.saif
    # KNOWN BLOCKER: this call aborts the run on 2018.3 because it is given no
    # object list. Adding -all does not help; see the evidence note in
    # v2/docs/evidence/soft16_power_activity_dump_e90e26b/. Left unchanged here
    # so the defect stays visible instead of being silently swallowed.
    if {[llength [info commands report_switching_activity]]} {report_switching_activity -file switching.rpt}
    set report [report_power -return_string]
    set f [open power.rpt w]
    puts $f $report
    close $f
    if {![regexp {\|\s*Dynamic\s*\(W\)\s*\|\s*([0-9.]+)} $report _ watts] || $watts <= 0} {
        error "No positive dynamic power value in report"
    }
    if {![regexp -nocase {Design Nets Matched\s*\|\s*([1-9][0-9,]*)} $report]} {
        error "No matched design nets in power report; rerun with BW_SAIF_MATCH=<file> to list them"
    }
    report_power -hier power -file power_hier.rpt
    set f [open dynamic_w.txt w]
    puts $f $watts
    close $f
} else {
    error "Unknown operation $operation"
}
