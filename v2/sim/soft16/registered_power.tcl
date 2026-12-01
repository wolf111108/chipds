lassign $argv operation checkpoint dest
open_checkpoint $checkpoint
if {[llength [get_ports -quiet sys_clk_p]] != 1 || [llength [get_cells -quiet u_dut]] != 1} {
    error "Expected the registered VC709 checkpoint with u_dut"
}
set clock [get_clocks core_clk]
if {[llength $clock] != 1 || abs([get_property PERIOD $clock]-5.0)>0.001} {error "Expected 200 MHz"}
if {$operation in {export export_window}} {
    if {$operation eq "export_window" && ![llength [filter [all_registers] {NAME =~ "*g_col_wire*drain_q*"}]]} {
        error "Expected the routed ACC snapshot bank for the registered PV replay"
    }
    foreach type {min max} {
        set path [get_timing_paths -delay_type $type -max_paths 1]
        if {[llength $path]!=1 || [get_property SLACK $path]<0} {error "Timing failed ($type)"}
    }
    report_route_status -file [file join $dest route_status.rpt]
    report_timing_summary -file [file join $dest timing.rpt]
    write_verilog -mode funcsim -force [file join $dest core.v]
} elseif {$operation in {report report_window}} {
    # Leave u_dut in the path after stripping the two simulation-only levels.
    if {$operation eq "report_window"} {
        read_saif -strip_path tb_bw/core core.saif
        report_power -file device_power.rpt
    } else {
        read_saif -strip_path tb_bw/core -out_file saif_match.rpt core.saif
    }
    # Small post-annotation audit, with resource data/control pins rather than
    # shared clock nets. The activity source column distinguishes SAIF from defaults.
    foreach {group pattern primitive pin} {
        bram  u_dut/*        RAMB*    ENARDEN
        pe    u_dut/*        DSP48E1  CEA2
        drain u_dut/*drain*  FD*      D
    } {
        set cells [get_cells -hier -filter "NAME =~ $pattern && REF_NAME =~ $primitive"]
        set probes {}
        foreach cell [lrange $cells 0 15] {
            set pins [get_pins -quiet -of_objects $cell -filter "REF_PIN_NAME == $pin"]
            if {[llength $pins]} {
                foreach net [get_nets -quiet -of_objects $pins] {lappend probes $net}
            }
        }
        if {[llength $probes]} {
            report_switching_activity -file activity_${group}.rpt [lsort -unique $probes]
        } else {
            puts "WARNING: no $group activity probes found"
        }
    }
    set report [report_power -hier power -return_string]
    set f [open power.rpt w]
    puts $f $report
    close $f
    if {![regexp -nocase {Design Nets Matched\s*\|\s*([1-9][0-9,]*)} $report]} {
        error "Missing matched SAIF nets: inspect power.rpt and the read_saif log"
    }
    if {![regexp -line {^\s*\|\s*u_dut(?:\s+\([^|]*\))?\s*\|\s*([0-9.]+)\s*\|} $report _ watts] || $watts<=0} {
        error "Missing u_dut hierarchy watts in power.rpt"
    }
    set f [open dynamic_w.txt w]
    puts $f $watts
    close $f
} else {error "Unknown operation $operation"}
