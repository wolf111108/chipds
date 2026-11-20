# Synthesis comparison for the W4 NPU accumulator backends.
# Produces the reports stored under fabric/ and dspacc/ in this directory.
# vivado -mode batch -source synth_acc.tcl -tclargs <outdir> P C dsp_acc
if {[llength $argv] != 4} {error "expected outdir P C dsp_acc"}
lassign $argv out p c dsp_acc
if {$dsp_acc ni {0 1}} {error "dsp_acc must be 0 or 1"}
# Adjust to the repository root on the host running the flow.
set root [file normalize [file join [file dirname [info script]] ../../../..]]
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
# The board file list carries Verilog files with SystemVerilog content.
set_property file_type SystemVerilog [get_files *.v]
set_property include_dirs [list [file join $root rtl_v2]] [current_fileset]
set_property verilog_define [list SYNTHESIS V2_P=$p V2_C=$c V2_W4_DSP_ACC=$dsp_acc] [current_fileset]
set_property top npu_core [current_fileset]
synth_design -top npu_core -mode out_of_context -flatten_hierarchy none
write_checkpoint -force [file join $out post_synth.dcp]
create_clock -name npu_clk -period 5.0 [get_ports clk]
set_clock_uncertainty 0.2 [get_clocks npu_clk]
set data_in [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_input_delay -clock npu_clk -max 1.0 $data_in
set_input_delay -clock npu_clk -min 0 $data_in
set_output_delay -clock npu_clk -max 1.0 [all_outputs]
set_output_delay -clock npu_clk -min 0 [all_outputs]
opt_design
write_checkpoint -force [file join $out post_opt.dcp]
# Contract check: one accumulator DSP per output lane, none in the fabric build.
set total [llength [get_cells -hier -filter {REF_NAME == DSP48E1}]]
set accs  [llength [get_cells -hier -filter {REF_NAME == DSP48E1 && NAME =~ *u_acc_dsp}]]
puts "DSP_TOTAL $total"
puts "DSP_ACC $accs"
if {$dsp_acc && $accs != $p*$c} {error "expected [expr {$p*$c}] accumulator DSP48E1s, got $accs"}
if {!$dsp_acc && $accs != 0} {error "fabric build must not contain accumulator DSP48E1s, got $accs"}
report_utilization -hierarchical -file [file join $out utilization_opt.rpt]
report_utilization -file [file join $out utilization_flat.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -file [file join $out timing_opt.rpt]
report_timing -delay_type max -sort_by slack -max_paths 20 -nworst 1 -path_type summary \
    -file [file join $out top_paths.rpt]
puts "SYNTH_ACC_DONE dsp_acc=$dsp_acc dsp_total=$total dsp_acc_cells=$accs"
