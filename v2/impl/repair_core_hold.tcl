# Vivado 2018.3. Run on the routed standalone soft16/L64 baseline.
source [file join [file dirname [info script]] setup_endpoints.tcl]
source [file join [file dirname [info script]] report_snapshot_paths.tcl]

proc save_text {name data} {
    set f [open $name w]
    puts $f $data
    close $f
}

proc measure {phase} {
    set timing [report_timing_summary -delay_type min_max -report_unconstrained -return_string]
    save_text ${phase}_timing.rpt $timing
    lassign [slack_summary $timing] wns tns sf whs ths hf wpws pf
    set route [report_route_status -return_string]
    save_text ${phase}_route.rpt $route
    foreach {key label} {total {routable nets} full {fully routed nets} errors {nets with routing errors}} {
        if {![regexp -nocase [format {# of %s\.+\s*:\s*([0-9,]+)} $label] $route -> n]} {
            error "Missing route counter: $label"
        }
        set $key [string map {, ""} $n]
    }
    set f [open summary.csv a]
    puts $f [join [list $phase $wns $tns $sf $whs $ths $hf $wpws $pf $total $full $errors] ,]
    close $f
    set f [open ${phase}_hold.tsv w]
    puts $f "slack_ns\tstartpoint\tendpoint"
    if {$hf} {
        foreach p [get_timing_paths -delay_type min -slack_lesser_than 0 -max_paths $hf -nworst 1] {
            puts $f "[get_property SLACK $p]\t[get_property STARTPOINT_PIN $p]\t[get_property ENDPOINT_PIN $p]"
        }
    }
    close $f
    return [expr {!$sf && !$hf && !$pf && $total > 0 && $total == $full && !$errors}]
}

proc repair {checkpoint output {directive ExploreWithAggressiveHoldFix}} {
    set checkpoint [file normalize $checkpoint]
    if {[file exists $output]} {error "Select a fresh output directory: $output"}
    file mkdir $output
    cd $output
    open_checkpoint $checkpoint
    if {[get_property TOP [current_design]] ne "v2_gemm_core"} {error "Expected v2_gemm_core"}
    if {abs([get_property PERIOD [get_clocks core_clk]]-5.0)>0.001} {error "Expected 5 ns core_clk"}
    save_text config.txt "tool=[version -short]\nsource_dcp=$checkpoint\ndirective=$directive\nthreads=[get_param general.maxThreads]"
    save_text summary.csv "phase,wns,tns,setup_failing,whs,ths,hold_failing,wpws,pulse_failing,routable,fully_routed,route_errors"
    if {[measure baseline]} {puts "Source checkpoint already passes"; return}
    phys_opt_design -directive $directive
    set passed [measure postopt]
    report_utilization -file postopt_util.rpt
    report_timing -delay_type min -max_paths 50 -file postopt_hold.rpt
    report_timing -delay_type max -max_paths 20 -file postopt_setup.rpt
    if {[file isfile [file join [file dirname $checkpoint] snapshot_bank.txt]]} {
        report_snapshot_paths
    }
    if {!$passed} {error "Timing or routing still fails; inspect summary.csv and postopt_hold.tsv"}
    write_checkpoint v2_gemm_core_routed.dcp
}
if {[llength $argv] ni {2 3}} {error "Expected: routed_core.dcp new_output_directory ?directive?"}
if {[catch {repair {*}$argv} msg]} {puts stderr $msg; exit 1}
exit 0
