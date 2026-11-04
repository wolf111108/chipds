# vivado -mode batch -source dse/dsp_packing/sim_unisim.tcl
set here [file dirname [file normalize [info script]]]
create_project -force packing_unisim [file join $here out unisim] -part xc7vx690tffg1761-2
add_files [file join $here packing.sv]
add_files -fileset sim_1 [file join $here tb_packing.sv]
set sim [get_filesets sim_1]
set_property top tb_packing $sim
set_property generic {HARD=1} $sim
set_property xsim.simulate.runtime all $sim
update_compile_order -fileset sim_1
launch_simulation -mode behavioral
close_sim
close_project
