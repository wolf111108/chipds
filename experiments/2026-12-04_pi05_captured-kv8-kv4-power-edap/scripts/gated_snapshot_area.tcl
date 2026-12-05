# Usage: vivado -mode batch -source gated_snapshot_area.tcl -tclargs dcp arm output_dir
lassign $argv dcp arm dest
open_checkpoint $dcp
set clk [get_clocks -quiet core_clk]
if {[llength $clk] != 1 || abs([get_property PERIOD $clk] - 5.0) > 0.001} {
    error "Expected a routed 200 MHz core"
}
if {![llength [filter [all_registers] {NAME =~ "*drain_q*"}]]} {
    error "Expected the accumulator snapshot bank"
}
set compact [llength [get_pblocks -quiet pblock_core]]
if {$compact != ($arm eq "rzg_pblock_6cr")} {error "Unexpected placement for $arm"}
set dsps [get_cells -quiet -hier -filter {REF_NAME == DSP48E1 && NAME =~ "u_dut/u_v2_pe_array/*"}]
if {[llength $dsps] != 425} {error "Expected 425 PE DSPs"}
foreach cell $dsps {
    set pin [get_pins -of_objects $cell -filter {REF_PIN_NAME == CEM}]
    set net [get_nets -quiet -of_objects $pin]
    if {[llength $net] != 1 || [string match "*<const*" $net]} {
        error "Missing dynamic CEM connection on $cell"
    }
}
report_utilization -hierarchical -file [file join $dest routed_hierarchy.rpt]
puts "RZG_AUDIT_PASS arm=$arm dynamic_cem=[llength $dsps]"
