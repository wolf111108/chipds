# vivado -mode batch -source dse/dsp_packing/sim_unisim.tcl
set here [file dirname [file normalize [info script]]]
set testbench tb_packing
if {[llength $argv] > 1} { error "Usage: sim_unisim.tcl ?tb_packing|tb_expanded|tb_dual_4x2?" }
if {[llength $argv]} { set testbench [lindex $argv 0] }
if {$testbench ni {tb_packing tb_expanded tb_dual_4x2}} { error "Unknown testbench $testbench" }
create_project -force ${testbench}_unisim [file join $here out unisim $testbench] -part xc7vx690tffg1761-2
add_files [glob [file join $here dsp *.sv]]
foreach rtl_file [lsort [glob [file join $here *.sv]]] {
    if {![string match "tb_*" [file tail $rtl_file]]} {
        add_files $rtl_file
    }
}
add_files -fileset sim_1 [file join $here ${testbench}.sv]
set sim [get_filesets sim_1]
set_property top $testbench $sim
set_property xsim.simulate.runtime all $sim
update_compile_order -fileset sim_1
launch_simulation -mode behavioral
close_sim
close_project
