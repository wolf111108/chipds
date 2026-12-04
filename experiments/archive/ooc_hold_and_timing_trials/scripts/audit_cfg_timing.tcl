# Read-only min/max STA on the original routed core and its registered integration.
# Usage: vivado -mode batch -source audit_cfg_timing.tcl -tclargs bare.dcp registered.dcp new_dir
proc pair {label args} {
    global summary
    foreach delay {min max} {
        set p [get_timing_paths -quiet -delay_type $delay -max_paths 1 {*}$args]
        if {![llength $p]} {error "No $delay path for $label"}
        puts $summary [join [list $label $delay [get_property SLACK $p] \
            [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]] "\t"]
        flush $summary
        report_timing -delay_type $delay -max_paths 1 -path_type full_clock_expanded \
            {*}$args -file ${label}_${delay}.rpt
    }
}
proc exact_pin {name} {
    return [get_pins -quiet -hierarchical -filter [format {NAME == "%s"} $name]]
}
proc audit {bare integrated out} {
    global summary
    set bare [file normalize $bare]
    set integrated [file normalize $integrated]
    if {[file exists $out]} {error "Choose a fresh output directory"}
    file mkdir $out
    cd $out
    set summary [open pairs.tsv w]
    puts $summary "case\ttype\tslack_ns\tstartpoint\tendpoint"
    open_checkpoint $bare
    if {[get_property TOP [current_design]] ne "v2_gemm_core"} {error "Expected bare core"}
    set src [get_ports -filter {NAME == "cfg_col[0]"}]
    set path [get_timing_paths -delay_type min -from $src -max_paths 1]
    set dest [get_property ENDPOINT_PIN $path]
    set sink [exact_pin $dest]
    pair bare_cfg_col -from $src -to $sink
    set exp [exact_pin {g_row_drain.u_row_drain/g_lane[23].exp_q_reg[6]/D}]
    pair bare_exp_all -to $exp
    pair bare_exp_we -from [get_ports cfg_we] -to $exp
    close_design
    open_checkpoint $integrated
    if {[get_property TOP [current_design]] ne "v2_resident_registered"} {error "Expected registered top"}
    set through [exact_pin {u_dut/cfg_col[0]}]
    set options {}
    if {[llength $through] && [llength [get_timing_paths -quiet -through $through -delay_type min -max_paths 1]]} {
        set options [list -through $through]
    } else {
        set ff [get_cells -quiet -hierarchical -regexp {(^|.*/)launch_q_reg\[cfg_col\]\[0\](_rep.*)?$}]
        if {![llength $ff]} {error "Cannot resolve integrated cfg_col bit 0 launch register or boundary pin"}
        set options [list -from $ff]
    }
    set sink [exact_pin u_dut/$dest]
    set label registered_same_pin
    if {![llength $sink] || ![llength [get_timing_paths -quiet -delay_type min {*}$options -to $sink -max_paths 1]]} {
        # Physical RAM names can change across implementations. Pair min/max at
        # the same integrated RAM endpoint and label it as an equivalent path.
        set cells [get_cells -quiet -hierarchical -filter {NAME =~ "u_dut/*scales_reg*" && IS_PRIMITIVE}]
        set path [get_timing_paths -quiet -delay_type min {*}$options -to $cells -max_paths 1]
        if {![llength $path]} {error "No integrated column-address path into scale memory"}
        set sink [exact_pin [get_property ENDPOINT_PIN $path]]
        set label registered_equivalent_ram
    }
    pair $label {*}$options -to $sink
    close $summary
    close_design
}
if {[llength $argv] != 3 || [catch {audit {*}$argv} msg]} {
    if {[info exists msg]} {puts stderr $msg}
    exit 1
}
exit 0
