lassign $argv operation checkpoint arg3 arg4
open_checkpoint $checkpoint
if {[llength [get_ports -quiet sys_clk_p]] != 1 || [llength [get_cells -quiet u_dut]] != 1} {
    error "Expected the registered VC709 checkpoint with u_dut"
}
set clock [get_clocks core_clk]
if {[llength $clock] != 1 || abs([get_property PERIOD $clock]-5.0)>0.001} {error "Expected 200 MHz"}
if {$operation in {export export_window export_any}} {
    set dest $arg3
    if {$operation eq "export_window" && ![llength [filter [all_registers] {NAME =~ "*drain_q*"}]]} {
        error "Expected the routed ACC snapshot bank for the registered PV replay"
    }
    foreach type {min max} {
        set path [get_timing_paths -delay_type $type -max_paths 1]
        if {[llength $path]!=1 || [get_property SLACK $path]<0} {error "Timing failed ($type)"}
    }
    report_route_status -file [file join $dest route_status.rpt]
    report_timing_summary -file [file join $dest timing.rpt]
    write_verilog -mode funcsim -force [file join $dest core.v]
} elseif {$operation in {report report_window report_saif}} {
    if {$operation eq "report_saif"} {
        set saif_file $arg3
        set out_dir $arg4
        file mkdir $out_dir
        read_saif -strip_path tb_bw/core $saif_file
        report_power -file [file join $out_dir device_power.rpt]
    } elseif {$operation eq "report_window"} {
        set out_dir "."
        read_saif -strip_path tb_bw/core core.saif
        report_power -file device_power.rpt
    } else {
        set out_dir "."
        read_saif -strip_path tb_bw/core -out_file saif_match.rpt core.saif
    }
    # Small post-annotation audit, with resource data/control pins rather than
    # shared clock nets. The activity source column distinguishes SAIF from defaults.
    foreach {group pattern primitive pin} {
        bram  u_dut/*        RAMB*    ENARDEN
        pe    u_dut/*        DSP48E1  CEA1
        drain u_dut/*drain*  FD*      D
    } {
        set cells [get_cells -hier -filter "NAME =~ $pattern && REF_NAME =~ $primitive"]
        set probes {}
        foreach cell [lrange $cells 0 15] {
            set pins [get_pins -quiet -of_objects $cell -filter "REF_PIN_NAME == $pin"]
            if {[llength $pins]} {
                foreach net [get_nets -quiet -of_objects $pins] {
                    if {[string first "<const" $net] < 0} {lappend probes $net}
                }
            }
        }
        if {[llength $probes]} {
            report_switching_activity -file [file join $out_dir activity_${group}.rpt] [lsort -unique $probes]
        } else {
            puts "WARNING: no $group activity probes found"
        }
    }
    set options [list -hier power -return_string]
    if {![catch {help -args report_power} usage] && [string first "-hierarchical_depth" $usage] >= 0} {
        lappend options -hierarchical_depth 8
    }
    set report [report_power {*}$options]
    set f [open [file join $out_dir power.rpt] w]
    puts $f $report
    close $f
    if {![regexp -nocase {Design Nets Matched\s*\|\s*([1-9][0-9]*)%\s*\(([0-9,]+)/([0-9,]+)\)} $report _ match_pct matched_nets total_nets]} {
        if {![regexp -nocase {Design Nets Matched\s*\|\s*([1-9][0-9,]*)} $report _ matched_nets]} {
            error "Missing matched SAIF nets: inspect power.rpt and the read_saif log"
        }
        set match_pct ""
        set total_nets ""
    }
    if {![regexp -line {^\s*\|\s*u_dut(?:\s+\([^|]*\))?\s*\|\s*([0-9.]+)\s*\|} $report _ watts] || $watts<=0} {
        error "Missing u_dut hierarchy watts in power.rpt"
    }
    regexp {\|\s*Total On-Chip Power \(W\)\s*\|\s*([0-9.]+)} $report _ total_w
    regexp {\|\s*Dynamic \(W\)\s*\|\s*([0-9.]+)} $report _ dev_dyn_w
    regexp {\|\s*Device Static \(W\)\s*\|\s*([0-9.]+)} $report _ dev_stat_w
    regexp {\|\s*Confidence Level\s*\|\s*([A-Za-z]+)} $report _ confidence
    set f [open [file join $out_dir dynamic_w.txt] w]
    puts $f $watts
    close $f
    if {$operation eq "report_saif"} {
        regsub -all {,} $matched_nets "" matched_clean
        regsub -all {,} $total_nets "" total_clean
        set jf [open [file join $out_dir summary.json] w]
        puts $jf [format "{
  \"u_dut_dynamic_w\": %s,
  \"device_dynamic_w\": %s,
  \"device_static_w\": %s,
  \"total_on_chip_w\": %s,
  \"match_pct\": %s,
  \"matched_nets\": %s,
  \"total_nets\": %s,
  \"confidence\": \"%s\"
}" $watts $dev_dyn_w $dev_stat_w $total_w \
            [expr {$match_pct eq "" ? "null" : $match_pct}] \
            [expr {$matched_clean eq "" ? "null" : $matched_clean}] \
            [expr {$total_clean eq "" ? "null" : $total_clean}] \
            $confidence]
        close $jf
    }
} else {error "Unknown operation $operation"}
