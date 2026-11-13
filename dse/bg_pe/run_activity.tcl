# Legal synthetic activity -> RTL SAIF -> annotate existing route checkpoint.
# Usage: run_activity.tcl routed_run_dir case a_zero_pct w_zero_pct w4|w8 ?samples?
# This is activity-annotated estimation, not post-route timing simulation.
if {[llength $argv] < 5 || [llength $argv] > 6} {
    error "Usage: run_activity.tcl routed_run_dir case a_zero_pct w_zero_pct w4|w8 ?samples?"
}
lassign $argv out name az wz mode samples
if {$samples eq ""} { set samples 4096 }
set out [file normalize $out]
set here [file dirname [file normalize [info script]]]
set root [file normalize [file join $here ../..]]
set generated [file join $here out generated]
set helper [file join $here activity.py]
set activity [string trim [exec python3 $helper $out $name $az $wz $mode --samples $samples]]
set f [open [file join $activity run.args] r]
lassign [read $f] period sample_count core
close $f
create_project -force activity_sim [file join $activity project] -part xc7vx690tffg1761-2
add_files [glob [file join $root rtl bg_pe *.sv]]
if {[string match bg8_* $name]} {
    add_files [glob [file join $root dse dsp_packing dsp *.sv]]
    foreach source [glob [file join $root dse dsp_packing *.sv]] {
        if {![string match tb_* [file tail $source]]} { add_files $source }
    }
}
add_files [file join $generated ${name}.sv]
if {$core ne "-"} { add_files [file join $generated ${core}.sv] }
add_files -fileset sim_1 [file join $activity tb_activity.sv]
set_property top tb_activity [get_filesets sim_1]
set_property xsim.simulate.runtime 0ns [get_filesets sim_1]
set_property xsim.elaborate.debug_level all [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation -mode behavioral
run [expr {64*$period}] ns
set saif [file join $activity activity.saif]
open_saif $saif
log_saif [get_objects -r /tb_activity/dut/*]
run [expr {$sample_count*$period}] ns
close_saif
close_sim
close_project
open_checkpoint [file join $out $name route.dcp]
read_saif -strip_path tb_activity/dut -out_file [file join $activity saif_annotation.rpt] $saif
report_power -file [file join $activity power_saif.rpt]
close_design
puts [exec python3 $helper $out $name $az $wz $mode --samples $samples --finish]
puts "Inspect saif_annotation.rpt and power confidence before interpreting savings."
