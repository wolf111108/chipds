# Real BMG-vs-model verification using the same public-interface scoreboard.
# Maintainer: chipds; 2026-11-01. Requires local Vivado; no board required.
# vivado -mode batch -source scripts/vivado/sim_bram.tcl
set repo_dir [file normalize [file join [file dirname [info script]] ../..]]
set work_dir [file join $repo_dir build bram_xsim]
create_project -force bram_xsim $work_dir -part xc7vx690tffg1761-2
set_property target_language Verilog [current_project]
set chipds_bram_source_only 1
source [file join $repo_dir scripts vivado create_bram_ip.tcl]
chipds_create_bram_ip [file join $work_dir ip]
foreach name {bram_sdp_128_model bram_sdp_128_ip bram_sdp_128 operand_store} {
    add_files [file join $repo_dir rtl_v2 memory ${name}.v]
}
add_files -fileset sim_1 [file join $repo_dir sim_v2 tb tb_operand_store_bram.sv]
set_property include_dirs [list [file join $repo_dir rtl_v2]] [get_filesets sources_1]
set_property include_dirs [list [file join $repo_dir rtl_v2]] [get_filesets sim_1]
set_property top tb_operand_store_bram [get_filesets sim_1]
set_property xsim.simulate.runtime all [get_filesets sim_1]
foreach profile {{2 48} {4 80} {8 256}} {
    lassign $profile p c
    foreach backend {0 1} {
        set defines [list V2_P=$p V2_C=$c V2_USE_BRAM_IP=$backend]
        set_property verilog_define $defines [get_filesets sources_1]
        set_property verilog_define $defines [get_filesets sim_1]
        set log_file [file join $work_dir run_${p}x${c}_backend${backend}.log]
        file delete -force $log_file
        set_property xsim.simulate.xsim.more_options "-log $log_file" [get_filesets sim_1]
        update_compile_order -fileset sim_1
        launch_simulation -mode behavioral
        close_sim
        if {![file exists $log_file]} {error "Missing simulation receipt: $log_file"}
        set stream [open $log_file r]
        set result [read $stream]
        close $stream
        if {![string match *SIM_V2_STORE_BRAM_PASS* $result] ||
            [regexp -nocase {fatal:|error:} $result]} {
            error "BRAM regression failed: $log_file"
        }
    }
}
close_project
puts "BRAM_XSIM_PASS: all three profiles passed both model and actual BMG"
