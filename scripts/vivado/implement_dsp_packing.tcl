# Out-of-context implementation of one 2x2 packed MAC group.
# vivado -mode batch -source scripts/vivado/implement_dsp_packing.tcl
# Optional: ... -tclargs 5.0  (clock period in ns; default is 200 MHz)
# Reports measure this core only, not the full accelerator or DDR interface.
set repo_dir [file normalize [file join [file dirname [info script]] ../..]]
set period_ns 5.0
if {[llength $argv] > 0} { set period_ns [lindex $argv 0] }
if {![string is double -strict $period_ns] || $period_ns <= 1.0} {
    error "Provide a numeric clock period >1.0 ns; review I/O budgets before tighter targets"
}
set report_dir [file join $repo_dir build dsp_packing_impl]
file mkdir $report_dir
foreach name {dsp48e1_mul_model dsp48e1_mul bg_dsp_pack_2x2 bg_dsp_mac_2x2} {
    read_verilog -sv [file join $repo_dir rtl dsp ${name}.sv]
}
synth_design -top bg_dsp_mac_2x2 -part xc7vx690tffg1761-2 \
    -mode out_of_context -generic {USE_DSP48E1=1 ACC_WIDTH=32}
create_clock -name core_clk -period $period_ns [get_ports clk]
set_clock_uncertainty 0.1 [get_clocks core_clk]
# Example core-boundary budgets; replace with the enclosing system's contract.
set_input_delay -clock core_clk 0.5 [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_output_delay -clock core_clk 0.5 [get_ports -filter {DIRECTION == OUT}]
set dsp_cells [get_cells -hierarchical -filter {REF_NAME == DSP48E1}]
if {[llength $dsp_cells] != 1} {
    error "Expected exactly one DSP48E1; found [llength $dsp_cells]"
}
report_utilization -file [file join $report_dir utilization_synth.rpt]
opt_design
place_design
phys_opt_design
route_design
report_utilization -file [file join $report_dir utilization_routed.rpt]
report_timing_summary -delay_type min_max -report_unconstrained \
    -file [file join $report_dir timing_routed.rpt]
report_drc -file [file join $report_dir drc.rpt]
write_checkpoint -force [file join $report_dir packed_mac_routed.dcp]
