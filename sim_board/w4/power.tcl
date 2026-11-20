# Routed VC709 NPU at the same 5 ns period as the profiled testbench.
# vivado -mode batch -source power.tcl -tclargs activity.saif P C strip_path ?dsp_acc?
# Use "-" for SAIF and strip_path to run implementation reports only in the current directory.
if {[llength $argv] ni {4 5}} {error "expected SAIF P C strip_path ?dsp_acc?"}
lassign $argv saif p c strip dsp_acc
if {$dsp_acc eq ""} {set dsp_acc 0}
if {$dsp_acc ni {0 1}} {error "dsp_acc must be 0 or 1"}
set root [file normalize [file join [file dirname [info script]] ../..]]
set out [file join [file dirname [file normalize $saif]] routed]
if {$dsp_acc} {set out "${out}_dspacc"}
file mkdir $out
set files {}
set fp [open [file join $root rtl_board filelist.f] r]
foreach f [split [read $fp] \n] {
    set f [string trim $f]
    if {$f eq "" || [regexp {^[+#]} $f]} {continue}
    lappend files [file join $root $f]
}
close $fp
create_project -in_memory -part xc7vx690tffg1761-2
add_files -norecurse $files
set_property file_type SystemVerilog [get_files *.v]
set_property include_dirs [list [file join $root rtl_v2]] [current_fileset]
set_property verilog_define [list SYNTHESIS V2_P=$p V2_C=$c V2_W4_DSP_ACC=$dsp_acc] [current_fileset]
set_property top npu_core [current_fileset]
synth_design -top npu_core -mode out_of_context -flatten_hierarchy none
create_clock -name npu_clk -period 5.0 [get_ports clk]
set_clock_uncertainty 0.2 [get_clocks npu_clk]
set data_in [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_input_delay -clock npu_clk -max 1.0 $data_in
set_input_delay -clock npu_clk -min 0 $data_in
set_output_delay -clock npu_clk -max 1.0 [all_outputs]
set_output_delay -clock npu_clk -min 0 [all_outputs]
opt_design
if {$dsp_acc} {
    set count [llength [get_cells -hier -filter {REF_NAME == DSP48E1 && NAME =~ *u_acc_dsp}]]
    if {$count != $p*$c} {error "expected [expr {$p*$c}] accumulator DSP48E1s, got $count"}
}
report_utilization -hierarchical -file [file join $out utilization_opt.rpt]
place_design
report_design_analysis -congestion -file [file join $out congestion_placed.rpt]
phys_opt_design
route_design
write_checkpoint -force [file join $out route.dcp]
report_route_status -file [file join $out route_status.rpt]
report_design_analysis -congestion -file [file join $out congestion_routed.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -file [file join $out timing.rpt]
report_utilization -hierarchical -file [file join $out utilization.rpt]
if {$saif eq "-"} {return}
read_saif -strip_path $strip -out_file [file join $out unmatched.rpt] $saif
set probe [get_nets -of_objects [get_ports {mem_rdata[0]}]]
if {![llength $probe]} {error "missing read-data input net"}
set activity [report_switching_activity -return_string $probe]
if {![regexp -nocase {\((S|SAIF)\)} $activity]} {error "mem_rdata bit 0 has no SAIF annotation: $activity"}
report_switching_activity -all -file [file join $out activity_sources.rpt]
report_power -hier all -hierarchical_depth 5 -file [file join $out power_hierarchical.rpt]
