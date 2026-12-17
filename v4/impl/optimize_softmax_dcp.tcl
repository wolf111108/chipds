# Vivado 2018.3. Target the single failing Softmax comparison in the
# buffered Snapshot12 OOC checkpoint. Each invocation uses a fresh directory.
source [file join [file dirname [info script]] ../../v2/impl/setup_endpoints.tcl]
set_param general.maxThreads 8

proc single {objects name} {
    if {[llength $objects] != 1} {error "Expected one $name, found [llength $objects]"}
    return [lindex $objects 0]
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
    set nb [llength [get_cells -hierarchical -filter {NAME =~ *drain_hold_lut_* && REF_NAME == LUT1}]]
    set f [open summary.csv a]
    puts $f [join [list $label $wns $tns $sf $whs $ths $hf $wpws $pf $total $full $errors $nb] ,]
    close $f
    puts "V4_STA $label WNS=$wns WHS=$whs setup=$sf hold=$hf pulse=$pf routed=$full/$total errors=$errors buffers=$nb"
    return [expr {$sf == 0 && $hf == 0 && $pf == 0 && $wns >= 0 && $whs >= 0 &&
                  $total > 0 && $full == $total && $errors == 0 && $nb == 768}]
}

proc reroute_branch {leaf} {
    set pin [single [get_pins u_int8_out_buf_softmax/$leaf] $leaf]
    if {[get_property DIRECTION $pin] ne "IN"} {error "Expected an input pin"}
    puts "V4_BRANCH $pin net=[get_nets -of_objects $pin]"
    # Preserve other loads on this multi-fanout net. Check all routes after
    # the delay-driven pass, since it may choose an occupied resource.
    route_design -unroute -pins $pin
    route_design -delay -pins $pin
    route_design -finalize
}

proc move_launch {} {
    set ff [single [get_cells {u_int8_out_buf_softmax/max_s1_m16_q_reg[14][2]}] launch]
    set sink [single [get_cells {u_int8_out_buf_softmax/max_s2_m2_q[1][7]_i_85}] comparator]
    set loc [get_property LOC $sink]
    if {![regexp {^SLICE_X([0-9]+)Y([0-9]+)$} $loc -> x y]} {error "Bad LUT location $loc"}
    # Search for an empty slice close to the first comparator, preferring
    # the side toward the original FF. Only move this one register.
    foreach delta {{-1 0} {0 1} {-1 1} {-2 0} {-2 1} {0 2} {-1 2} {-2 2} {1 0} {0 -1} {-3 1} {-3 2} {-2 3}} {
        lassign $delta dx dy
        set site [get_sites -quiet [format SLICE_X%dY%d [expr {$x+$dx}] [expr {$y+$dy}]]]
        if {![llength $site] || [llength [get_cells -quiet -of_objects $site]]} {continue}
        puts "V4_MOVE $ff [get_property LOC $ff] -> $site (first LUT $loc)"
        place_cell [list $ff $site]
        route_design -preserve
        return
    }
    error "No empty local site near $loc"
}

proc optimize {dcp method} {
    open_checkpoint $dcp
    if {[llength [get_clocks]] != 1 || [get_property PERIOD [get_clocks clk]] != 5.0} {
        error "Expected 5 ns single-clock checkpoint"
    }
    set f [open summary.csv w]
    puts $f "stage,wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing,routable,fully_routed,route_errors,drain_buffers"
    close $f
    if {$method ne "verify"} {
        set worst [single [get_timing_paths -setup -max_paths 1] worst_path]
        set start [get_property STARTPOINT_PIN $worst]
        set end [get_property ENDPOINT_PIN $worst]
        puts "V4_INPUT $start -> $end slack=[get_property SLACK $worst]"
        if {$start ni {{u_int8_out_buf_softmax/max_s1_m16_q_reg[14][2]/C} {u_int8_out_buf_softmax/max_s1_m16_q_reg[14][2]/Q}} ||
            $end ne {u_int8_out_buf_softmax/max_s2_m2_q_reg[1][3]/D}} {
            error "Input critical path differs from the selected Softmax DCP"
        }
        measure baseline
        switch -- $method {
            critical {phys_opt_design -placement_opt -routing_opt}
            last_branch {reroute_branch {max_s2_m2_q[1][3]_i_1/I1}}
            middle_branch {reroute_branch {max_s2_m2_q[1][7]_i_15/I3}}
            first_branch {reroute_branch {max_s2_m2_q[1][7]_i_85/I3}}
            move {move_launch}
            explore {phys_opt_design -directive AggressiveExplore}
            default {error "Unknown method $method"}
        }
    }
    set passed [measure routed]
    report_timing -delay_type max -max_paths 20 -file routed_setup.rpt
    report_timing -delay_type min -max_paths 20 -file routed_hold.rpt
    report_timing -delay_type max -from [get_cells {u_int8_out_buf_softmax/max_s1_m16_q_reg[14][2]}] \
        -to [get_cells {u_int8_out_buf_softmax/max_s2_m2_q_reg[1][3]}] -file softmax_path.rpt
    if {!$passed} {exit 2}
    if {$method eq "verify"} {
        report_utilization -file routed_util.rpt
        report_utilization -hierarchical -hierarchical_depth 3 -file routed_hierarchy.rpt
    } else {
        write_checkpoint v4_gemm_core_routed.dcp
    }
    puts "V4_OOC_PASS $method"
}
if {[catch {optimize {*}$argv} message]} {
    puts stderr $::errorInfo
    exit 1
}
exit 0
