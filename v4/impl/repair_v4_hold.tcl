# Run in a fresh output directory with Vivado 2018.3.
# -tclargs <previous mode directory> <aggressive|buffered>
set here [file dirname [file normalize [info script]]]
source [file join $here ../../v2/impl/setup_endpoints.tcl]
source [file join $here buffer_drain.tcl]
set_param general.maxThreads 8
proc stage {name} {
    set f [open stage.txt w]
    puts $f $name
    close $f
    puts "V4_STAGE $name [clock format [clock seconds]]"
}
proc measure {label} {
    set timing [report_timing_summary -delay_type min_max -return_string]
    set status [report_route_status -return_string]
    foreach {suffix data} [list timing $timing status $status] {
        set f [open ${label}_${suffix}.rpt w]
        puts $f $data
        close $f
    }
    lassign [slack_summary $timing] wns tns sf whs ths hf wpws pf
    foreach {key what} {total {routable nets} full {fully routed nets} errors {nets with routing errors}} {
        if {![regexp [format {# of %s\.+\s*:\s*([0-9,]+)} $what] $status -> n]} {
            error "Missing route counter $what"
        }
        set $key [string map {, ""} $n]
    }
    set f [open summary.csv a]
    puts $f [join [list $label $wns $tns $sf $whs $ths $hf $wpws $pf $total $full $errors] ,]
    close $f
    puts "V4_TIMING $label WNS=$wns WHS=$whs setup_failing=$sf hold_failing=$hf routed=$full/$total errors=$errors"
    set f [open ${label}_hold.tsv w]
    puts $f "slack_ns\tstartpoint\tendpoint"
    if {$hf} {
        foreach p [get_timing_paths -delay_type min -slack_lesser_than 0 -max_paths $hf -nworst 1] {
            puts $f "[get_property SLACK $p]\t[get_property STARTPOINT_PIN $p]\t[get_property ENDPOINT_PIN $p]"
        }
    }
    close $f
    return [expr {!$sf && !$hf && !$pf && $total > 0 && $total == $full && !$errors}]
}
proc repair {base method} {
    if {$method ni {aggressive buffered}} {error "Unknown method $method"}
    set kind [expr {$method eq "aggressive" ? "routed" : "synth"}]
    set dcp [file normalize [file join $base v4_gemm_core_${kind}.dcp]]
    stage open_$kind
    open_checkpoint $dcp
    if {[llength [get_clocks]] != 1 || [get_property PERIOD [get_clocks clk]] != 5.0} {
        error "Expected the original 5 ns clock"
    }
    set f [open summary.csv w]
    puts $f "stage,wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing,routable,fully_routed,route_errors"
    close $f
    if {$method eq "aggressive"} {
        stage baseline
        if {![measure baseline]} {
            stage aggressive_hold_fix
            phys_opt_design -aggressive_hold_fix
            # Post-route phys_opt normally leaves the design fully routed.
            if {![regexp {nets with routing errors\.+\s*:\s*0\s*:} [report_route_status -return_string]]} {
                stage reroute
                route_design
            }
        }
    } else {
        stage buffer_drain
        buffer_drain [expr {64 * 12}]
        stage opt_design
        opt_design
        stage place_design
        place_design
        stage phys_opt_design
        phys_opt_design
        stage route_design
        route_design
        if {![measure initial_route]} {
            stage postroute_opt
            write_checkpoint initial_route.dcp
            set hold [get_property SLACK [get_timing_paths -hold -max_paths 1]]
            if {$hold < 0} {
                phys_opt_design -directive ExploreWithAggressiveHoldFix
            } else {
                phys_opt_design -directive AggressiveExplore
            }
            route_design -directive Explore
        }
    }
    stage final_reports
    set pass [measure routed]
    report_timing -delay_type max -max_paths 20 -file routed_setup.rpt
    report_timing -delay_type min -max_paths 20 -file routed_hold.rpt
    report_utilization -file routed_util.rpt
    report_utilization -hierarchical -hierarchical_depth 3 -file routed_hierarchy.rpt
    if {$method eq "buffered"} {
        set bufs [get_cells -hierarchical -filter {NAME =~ *drain_hold_lut_* && REF_NAME == LUT1}]
        puts "V4_ROUTED_BUFFERS [llength $bufs]"
        if {[llength $bufs] != 768} {error "Missing FIFO buffers after route"}
    }
    write_checkpoint v4_gemm_core_routed.dcp
    if {!$pass} {
        stage routed_checks_failed
        exit 2
    }
    stage routed_ooc_pass
    puts "V4_OOC_PASS $method"
}
if {[catch {repair {*}$argv} msg]} {
    puts stderr $::errorInfo
    stage tool_error
    exit 1
}
exit 0
