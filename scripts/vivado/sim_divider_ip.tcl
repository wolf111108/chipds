# Real AMD model test, separate from portable interface-emulator tests.
# First: python -m sim_board.generate build/divider_vectors
# Then: vivado -mode batch -source scripts/vivado/sim_divider_ip.tcl
set root [file normalize [file join [file dirname [info script]] ../..]]
set build [file join $root build divider_ip_test]
set vectors [file join $root build divider_vectors division.txt]
if {![file exists $vectors]} {error "Generate build/divider_vectors first"}
create_project -force divider_ip_test $build -part xc7vx690tffg1761-2
set_property target_language Verilog [current_project]
source [file join $root scripts vivado create_divider_ip.tcl]
chipds_create_divider_ip
foreach f {rtl_npu/udiv_iter.v rtl_npu/npu_divider_ip.v rtl_npu/npu_divider.v sim_board/rv_check.sv sim_board/tb_divider.sv} {
    add_files -norecurse [file join $root $f]
}
set_property file_type SystemVerilog [get_files *.v]
set_property top tb_divider [get_filesets sim_1]
set_property verilog_define {DIV_USE_IP=1} [get_filesets sim_1]
set_property xsim.simulate.runtime all [get_filesets sim_1]
set_property xsim.simulate.xsim.more_options "-testplusarg VECTORS=$vectors" [get_filesets sim_1]
launch_simulation
close_sim
set logs [glob -nocomplain [file join $build divider_ip_test.sim sim_1 behav xsim *.log]]
set passed 0
foreach f $logs {
    set h [open $f r];set text [read $h];close $h
    if {[regexp {DIVIDER_PASS vectors=[0-9]+ reset_cancel=1} $text]} {set passed 1}
    if {[regexp {DIV_MISMATCH|DIV_TIMEOUT|DIV_RESET|Fatal:} $text]} {error "Real divider simulation failed: $f"}
}
if {!$passed} {error "Missing real Divider Generator test PASS marker; inspect $logs"}
puts "REAL_DIVIDER_IP_PASS"
