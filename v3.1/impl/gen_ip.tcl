# Source in a fresh Vivado 2018.3 project.
set_property board_part xilinx.com:vc709:part0:1.8 [current_project]
set preset [file join $::env(XILINX_VIVADO) data boards board_files vc709 1.8 mig_j1.prj]
create_ip -name mig_7series -vendor xilinx.com -library ip -version 4.2 -module_name mig_j1
set_property CONFIG.XML_INPUT_FILE $preset [get_ips mig_j1]
create_ip -name vio -vendor xilinx.com -library ip -version 3.0 -module_name v31_vio
set_property -dict [list CONFIG.C_NUM_PROBE_IN 3 CONFIG.C_NUM_PROBE_OUT 4] [get_ips v31_vio]
set_property -dict [list CONFIG.C_PROBE_IN0_WIDTH 8 CONFIG.C_PROBE_IN1_WIDTH 256 \
    CONFIG.C_PROBE_IN2_WIDTH 256 CONFIG.C_PROBE_OUT0_WIDTH 3 \
    CONFIG.C_PROBE_OUT1_WIDTH 160 CONFIG.C_PROBE_OUT2_WIDTH 256 \
    CONFIG.C_PROBE_OUT3_WIDTH 256] [get_ips v31_vio]
generate_target all [get_ips {mig_j1 v31_vio}]
