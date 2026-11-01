# Generate the fixed native BMG bank types used by bram_sdp_128_ip.
# Maintainer: chipds; 2026-11-01; VC709 / blk_mem_gen 8.4.
# Standalone: vivado -mode batch -source scripts/vivado/create_bram_ip.tcl
# Source-only callers set chipds_bram_source_only=1, then call the procedure.
proc chipds_create_bram_ip {output_dir} {
    file mkdir $output_dir
    set generated {}
    foreach depth {12 24 48 144 288 768} {
        set name chipds_bram_128x${depth}
        if {[llength [get_ips -quiet $name]] != 0} {
            error "IP already exists: $name; use a fresh project"
        }
        create_ip -name blk_mem_gen -vendor xilinx.com -library ip \
            -version 8.4 -module_name $name -dir $output_dir
        set_property -dict [list \
            CONFIG.Interface_Type {Native} \
            CONFIG.Memory_Type {Simple_Dual_Port_RAM} \
            CONFIG.Assume_Synchronous_Clk {true} \
            CONFIG.ecctype {NO_ECC} \
            CONFIG.Enable_32bit_Address {false} \
            CONFIG.Write_Width_A {128} \
            CONFIG.Write_Depth_A $depth \
            CONFIG.Read_Width_B {128} \
            CONFIG.Use_Byte_Write_Enable {true} \
            CONFIG.Byte_Size {8} \
            CONFIG.Enable_A {Use_ENA_Pin} \
            CONFIG.Enable_B {Use_ENB_Pin} \
            CONFIG.Operating_Mode_A {READ_FIRST} \
            CONFIG.Register_PortB_Output_of_Memory_Primitives {false} \
            CONFIG.Register_PortB_Output_of_Memory_Core {false} \
            CONFIG.Use_RSTA_Pin {false} \
            CONFIG.Use_RSTB_Pin {false} \
            CONFIG.Pipeline_Stages {0} \
            CONFIG.Use_REGCEB_Pin {false} \
            CONFIG.Load_Init_File {false}] [get_ips $name]
        set xci [get_files -of_objects [get_ips $name] -filter {FILE_TYPE == IP}]
        # Global synthesis includes the generated RTL; no stale OOC checkpoint.
        set_property generate_synth_checkpoint false $xci
        generate_target all [get_ips $name]
        lappend generated $name
    }
    return $generated
}
if {![info exists chipds_bram_source_only] || !$chipds_bram_source_only} {
    set repo_dir [file normalize [file join [file dirname [info script]] ../..]]
    create_project -in_memory -part xc7vx690tffg1761-2
    set_property target_language Verilog [current_project]
    chipds_create_bram_ip [file join $repo_dir build bram_ip]
}
