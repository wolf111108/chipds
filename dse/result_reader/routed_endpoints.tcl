# Single-clock NPU DSE. Attribute each failing endpoint to its destination
# hierarchy, counting only the worst path to that endpoint for each check.
proc npu_endpoint_counts {fp check delay} {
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
    foreach pin $endpoints slack $slacks {
        # Remove the leaf primitive and pin. A top-level port has no hierarchy.
        set hierarchy [lrange [split $pin /] 0 end-2]
        set module [lindex $hierarchy 0]
        if {$module eq ""} {
            set module npu_core
        } elseif {$module eq "u_bsc_accel_v2" && [llength $hierarchy] > 1} {
            set module [join [lrange $hierarchy 0 1] /]
        }
        if {![dict exists $stats $module]} {dict set stats $module {0 0.0 0.0}}
        lassign [dict get $stats $module] count worst total
        dict set stats $module [list [incr count] [expr {min($worst,$slack)}] [expr {$total+$slack}]]
    }
    foreach module [lsort [dict keys $stats]] {
        lassign [dict get $stats $module] count worst total
        puts $fp [format "%s,%s,%d,%.3f,%.3f" $check $module $count $worst $total]
    }
}

proc npu_routed_diagnostics {} {
    set fp [open routed_failing_endpoints.csv w]
    puts $fp "check,destination_module,failing_endpoints,worst_slack_ns,total_negative_slack_ns"
    npu_endpoint_counts $fp setup max
    npu_endpoint_counts $fp hold min
    close $fp

    set regs [all_registers]
    set inputs [get_ports -filter {DIRECTION == IN && NAME != clk}]
    report_timing -delay_type min -from $regs -to $regs -max_paths 20 \
        -file routed_hold_reg_to_reg.rpt
    report_timing -delay_type min -from $inputs -to $regs -max_paths 20 \
        -file routed_hold_input_to_reg.rpt
}
