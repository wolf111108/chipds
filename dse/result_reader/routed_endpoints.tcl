# Single-clock NPU DSE. Attribute each failing endpoint to its destination
# hierarchy, counting only the worst path to that endpoint for each check.
proc npu_add_slack {stats_var key slack} {
    upvar 1 $stats_var stats
    if {![dict exists $stats $key]} {dict set stats $key {0 0.0 0.0}}
    lassign [dict get $stats $key] count worst total
    dict set stats $key [list [incr count] [expr {min($worst,$slack)}] [expr {$total+$slack}]]
}

proc npu_endpoint_counts {fp mac_fp check delay} {
    set limit 131072
    while {1} {
        set paths [get_timing_paths -delay_type $delay -slack_lesser_than 0 \
                       -nworst 1 -max_paths $limit]
        if {[llength $paths] < $limit} {break}
        unset paths
        set limit [expr {2 * $limit}]
    }
    if {![llength $paths]} {return}

    set endpoints [get_property ENDPOINT_PIN $paths]
    set slacks [get_property SLACK $paths]
    unset paths
    set stats [dict create]
    set mac_stats [dict create]
    foreach pin $endpoints slack $slacks {
        # Remove the leaf primitive and pin. A top-level port has no hierarchy.
        set hierarchy [lrange [split $pin /] 0 end-2]
        set module [lindex $hierarchy 0]
        if {$module eq ""} {
            set module npu_core
        } elseif {$module eq "u_bsc_accel_v2" && [llength $hierarchy] > 1} {
            set module [join [lrange $hierarchy 0 1] /]
        }
        npu_add_slack stats $module $slack
        if {$check eq "setup" && [string match "u_bsc_accel_v2/g_w4.u_dsp_mac_array/*" $pin]} {
            npu_add_slack mac_stats [lindex [split $pin /] end] $slack
        }
    }
    foreach leaf [lsort [dict keys $mac_stats]] {
        lassign [dict get $mac_stats $leaf] count worst total
        puts $mac_fp [format "%s,%d,%.3f,%.3f" $leaf $count $worst $total]
    }
    foreach module [lsort [dict keys $stats]] {
        lassign [dict get $stats $module] count worst total
        puts $fp [format "%s,%s,%d,%.3f,%.3f" $check $module $count $worst $total]
    }
}

# Inspect the implemented drivers as well as the RTL group size. The leaf
# pins reached from each Q include loads across preserved tile hierarchies.
proc npu_w4_clear_fanout {} {
    set fp [open routed_w4_clear_fanout.csv w]
    puts $fp "clear_register,leaf_input_pins"
    set cells [get_cells -quiet -hier -filter {REF_NAME =~ FD* && NAME =~ *g_clear*acc_clear_q*}]
    foreach cell $cells {
        set q [get_pins -of_objects $cell -filter {REF_PIN_NAME == Q}]
        set net [get_nets -of_objects $q]
        set sinks [get_pins -quiet -leaf -of_objects $net -filter {DIRECTION == IN}]
        puts $fp "$cell,[llength $sinks]"
    }
    close $fp
}

proc npu_routed_diagnostics {} {
    npu_w4_clear_fanout
    set fp [open routed_failing_endpoints.csv w]
    puts $fp "check,destination_module,failing_endpoints,worst_slack_ns,total_negative_slack_ns"
    set mac_fp [open routed_w4_setup_pins.csv w]
    puts $mac_fp "endpoint_pin,failing_endpoints,worst_slack_ns,total_negative_slack_ns"
    npu_endpoint_counts $fp $mac_fp setup max
    npu_endpoint_counts $fp $mac_fp hold min
    close $mac_fp
    close $fp

    set regs [all_registers]
    set inputs [get_ports -filter {DIRECTION == IN && NAME != clk}]
    report_timing -delay_type min -from $regs -to $regs -max_paths 20 \
        -file routed_hold_reg_to_reg.rpt
    report_timing -delay_type min -from $inputs -to $regs -max_paths 20 \
        -file routed_hold_input_to_reg.rpt
}
