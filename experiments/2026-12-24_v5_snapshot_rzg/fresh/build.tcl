# VC709 J1, same implementation sequence as V3.1. No bitstream.
set impl [file join $::env(ROOT) v5 impl]
set root [file normalize [file join $impl ../..]]
source [file join $root v2 impl setup_endpoints.tcl]
set_param general.maxThreads 4

proc stage {name} {
    set f [open stage.txt w]
    puts $f $name
    close $f
    puts "V5_STAGE $name [clock format [clock seconds]]"
}

stage generate_ip
create_project v5 ./project -part xc7vx690tffg1761-2
source [file join $root v4.1 impl gen_ip.tcl]
set rtl [file normalize [file join [pwd] prepared_rtl]]
puts [exec sha256sum --quiet -c ../fresh.sha256]
set f [open [file join $rtl files.f] r]
set files [split [string trim [read $f]] "\n"]
close $f
lappend files [file join $rtl v5_vc709.sv]
add_files -norecurse $files
add_files -fileset constrs_1 -norecurse [file join $root v4.1 impl vc709.xdc]
set_property top v5_vc709 [current_fileset]
set_property verilog_define {V2_ACC_SNAPSHOT V2_ROW_ZERO_GATE} [current_fileset]
update_compile_order -fileset sources_1
stage synthesis
launch_runs synth_1 -jobs 3
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {error "synthesis failed"}
open_run synth_1
report_utilization -hierarchical -file synth_hierarchy.rpt
stage opt_design
opt_design
set unresolved [get_cells -hierarchical -quiet -filter {IS_BLACKBOX == 1}]
if {[llength $unresolved]} {error "unresolved black boxes after opt_design: $unresolved"}
set debug_cells [get_cells -hierarchical -quiet -filter {REF_NAME =~ v41_vio* || REF_NAME =~ dbg_hub*}]
if {[llength $debug_cells]} {error "unexpected debug IP: $debug_cells"}
# Both trials use identical RTL, MIG and XDC. Keep the original placer
# available for a direct comparison with the timing-oriented strategy.
set placer Explore
if {[llength $argv]} {set placer [lindex $argv 0]}
if {$placer ni {Explore ExtraTimingOpt}} {error "Unsupported placer $placer"}
stage place_design
place_design -directive $placer
stage phys_opt_design
phys_opt_design -directive AggressiveFanoutOpt
phys_opt_design -directive AggressiveExplore
report_timing_summary -delay_type min_max -file placed_timing.rpt
stage route_design
route_design -directive AggressiveExplore

# Retain each attempt, including the exact paths for endpoint attribution.
proc capture_route {dir} {
    file mkdir $dir
    write_checkpoint [file join $dir routed.dcp]
    report_route_status -file [file join $dir routed_status.rpt]
    report_timing_summary -delay_type min_max -report_unconstrained -file [file join $dir routed_timing.rpt]
    foreach type {max min} {
        set slack($type) [get_property SLACK [get_timing_paths -delay_type $type -max_paths 1]]
        if {$slack($type) < 0} {
            set paths [get_timing_paths -delay_type $type -slack_lesser_than 0 -nworst 1 -max_paths 50000]
            set fp [open [file join $dir failing_$type.tsv] w]
            foreach s [get_property STARTPOINT_PIN $paths] e [get_property ENDPOINT_PIN $paths] v [get_property SLACK $paths] {
                puts $fp "$v\t$s\t$e"
            }
            close $fp
        }
    }
    puts "ROUTE $dir WNS=$slack(max) WHS=$slack(min)"
    return [list $slack(max) $slack(min)]
}
lassign [capture_route first] wns whs
if {$wns < 0 || $whs < 0} {
    stage postroute_phys_opt
    if {$whs < 0} {
        phys_opt_design -directive ExploreWithHoldFix
    } else {
        phys_opt_design -directive Explore
    }
    stage postroute_reroute
    route_design -directive NoTimingRelaxation -tns_cleanup
    capture_route .
} else {
    foreach f {routed.dcp routed_status.rpt routed_timing.rpt} {
        file copy [file join first $f] $f
    }
}
stage reports
report_utilization -file routed_util.rpt
report_utilization -hierarchical -file routed_hierarchy.rpt
check_timing -verbose -file check_timing.rpt
report_clocks -file clocks.rpt
report_drc -file drc.rpt
set drc_errors 0
foreach violation [get_drc_violations -quiet] {
    if {[string equal -nocase [get_property SEVERITY $violation] Error]} {incr drc_errors}
}
report_power -file vectorless_power.rpt

set f [open routed_timing.rpt r]
lassign [slack_summary [read $f]] wns tns sf whs ths hf wpws pf
close $f
set f [open routed_status.rpt r]
set status [read $f]
close $f
foreach {key what} {total {routable nets} full {fully routed nets} errors {nets with routing errors}} {
    if {![regexp [format {# of %s\.+\s*:\s*([0-9,]+)} $what] $status -> n]} {
        error "Missing route counter $what"
    }
    set $key [string map {, ""} $n]
}
set f [open summary.csv w]
puts $f "wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing,routable,fully_routed,route_errors,drc_errors"
puts $f [join [list $wns $tns $sf $whs $ths $hf $wpws $pf $total $full $errors $drc_errors] ,]
close $f
if {$sf || $hf || $pf || !$total || $total != $full || $errors || $drc_errors} {
    stage routed_checks_failed
    error "inspect summary.csv and raw reports"
}
stage completed
