# Inspect paths entering and leaving the PE drain bank after routing.
# Synthesized names can change when registers are replicated or absorbed.
proc report_snapshot_paths {} {
    set bank [filter [all_registers] {NAME =~ "*g_col_wire*drain_q*"}]
    set fh [open snapshot_bank.txt w]
    puts $fh "matched_drain_registers=[llength $bank]"
    close $fh
    if {![llength $bank]} {
        puts "WARNING: No named drain_q registers found. Inspect routed_hierarchy.rpt and the routed DCP."
        return
    }
    foreach {check delay} {setup max hold min} {
        foreach {group direction} {to_bank -to from_bank -from} {
            report_timing -delay_type $delay -max_paths 20 $direction $bank \
                -file snapshot_${check}_${group}.rpt
        }
    }
}
