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
    # One annotated design serves both the summary and the hierarchy.
    set options [list -hier power -return_string]
    if {![catch {help -args report_power} usage] && [string first "-hierarchical_depth" $usage] >= 0} {
        lappend options -hierarchical_depth 8
    }
    set report [report_power {*}$options]
    set f [open power.rpt w]
    puts $f $report
    close $f
    if {![regexp {\|\s*Dynamic\s*\(W\)\s*\|\s*([0-9.]+)} $report _ watts] || $watts <= 0} {
        error "No positive dynamic power value in report"
    }
    set matched [regexp -nocase {Design Nets Matched\s*\|\s*([1-9][0-9,]*)} $report]
    if {!$matched && [file exists vivado.log]} {
        set log [open vivado.log r]
        set matched [regexp -line -nocase {^INFO: \[Power 33-26\] Design nets matched = [1-9][0-9,]* of [0-9,]+} [read $log]]
        close $log
    }
    if {!$matched} {error "Missing positive SAIF match count in power.rpt and vivado.log"}
    file copy -force power.rpt power_hier.rpt
    set audit [open activity_status.tsv w]
    puts $audit "group\tprobes\tstatus"
    foreach {group filter pin} {
        ia_bram {REF_NAME =~ RAMB* && NAME =~ *u_mm_tile_ram_act*} EN*
        weight_bram {REF_NAME =~ RAMB* && NAME =~ *u_mm_tile_ram_weight*} EN*
        pe_dsp {REF_NAME =~ DSP48* && NAME =~ *u_v2_pe_array*} P*
        drain {REF_NAME =~ FD* && NAME =~ *u_row_drain*} D
    } {
        set probes {}
        foreach cell [lrange [get_cells -quiet -hier -filter $filter] 0 15] {
            set pins [get_pins -quiet -of_objects $cell -filter "DIRECTION != INOUT && REF_PIN_NAME =~ $pin"]
            foreach signal [lrange $pins 0 1] {
                foreach net [get_nets -quiet -of_objects $signal] {lappend probes $net}
            }
        }
        set probes [lsort -unique $probes]
        set status NO_PROBES
        if {[llength $probes]} {
            set status OK
            if {[catch {report_switching_activity -file activity_${group}.rpt $probes} message]} {
                set status "ERROR: $message"
            }
        }
        puts $audit "$group\t[llength $probes]\t$status"
    }
    close $audit
    set f [open dynamic_w.txt w]
    puts $f $watts
    close $f
} else {
    error "Unknown operation $operation"
}
