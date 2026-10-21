# Run from Vivado batch mode; no board is required.
# vivado -mode batch -source scripts/vivado/sim_dsp_packing.tcl
# This script is provided for the installed Vivado/UNISIM validation stage.
set repo_dir [file normalize [file join [file dirname [info script]] ../..]]
set work_dir [file join $repo_dir build dsp_packing_xsim]
create_project -force dsp_packing_xsim $work_dir -part xc7vx690tffg1761-2
set_property target_language Verilog [current_project]
set rtl_files [list \
    [file join $repo_dir rtl dsp dsp48e1_mul_model.sv] \
    [file join $repo_dir rtl dsp dsp48e1_mul.sv] \
    [file join $repo_dir rtl dsp bg_dsp_pack_2x2.sv] \
    [file join $repo_dir rtl dsp bg_dsp_mac_2x2.sv]]
add_files $rtl_files
add_files -fileset sim_1 [file join $repo_dir tests dsp tb_dsp_packing.sv]
set_property top tb_dsp_packing [get_filesets sim_1]
set_property xsim.simulate.runtime all [get_filesets sim_1]
foreach backend {0 1} {
    set_property generic "USE_DSP48E1=$backend" [get_filesets sim_1]
    update_compile_order -fileset sim_1
    launch_simulation -mode behavioral
    close_sim
}
close_project
