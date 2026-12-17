# Source in a fresh Vivado 2018.3 project.
set_property board_part xilinx.com:vc709:part0:1.8 [current_project]
set preset [file join $::env(XILINX_VIVADO) data boards board_files vc709 1.8 mig_j1.prj]
create_ip -name mig_7series -vendor xilinx.com -library ip -version 4.2 -module_name mig_j1
set_property CONFIG.XML_INPUT_FILE $preset [get_ips mig_j1]
generate_target all [get_ips mig_j1]
