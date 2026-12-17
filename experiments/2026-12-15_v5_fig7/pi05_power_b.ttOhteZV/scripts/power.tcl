lassign $argv dcp saif
set_param general.maxThreads 4
open_checkpoint $dcp
if {[get_property PERIOD [get_clocks clk_pll_i]] != 5.0} {error "Expected J1 UI 200 MHz"}
foreach c {system_i/core system_i/reader system_i/reorder memory} {
    if {[llength [get_cells -quiet $c]] != 1} {error "Missing instance $c"}
}
if {$saif eq "export"} {
    write_verilog -mode funcsim -force full.v
} else {
    read_saif -strip_path sim_tb_top/dut $saif
    report_power -hier power -hierarchical_depth 6 -file power.rpt
    # Include the entire design, not just high-activity nets. Keep local evidence
    # on tmpfs during Vivado execution to avoid small-write amplification on NFS.
    set nets [get_nets -hierarchical -filter {TYPE != POWER && TYPE != GROUND}]
    report_switching_activity -file [file join [file dirname $saif] activity.rpt] $nets
    puts "V41_POWER_COMPLETE [llength $nets]"
}
