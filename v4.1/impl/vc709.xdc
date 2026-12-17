# VC709 1.8 part0_pins.xml. MIG owns the DDR pins and differential clock.
set_property -dict {PACKAGE_PIN AV40 IOSTANDARD LVCMOS18} [get_ports sys_rst]
# Same VC709 pins as boards/vc709/board_v1.xdc. Only the first RX
# synchronizer samples the asynchronous input. No UI paths are waived.
set_property -dict {PACKAGE_PIN AU33 IOSTANDARD LVCMOS18} [get_ports uart_rxd]
set_property -dict {PACKAGE_PIN AM39 IOSTANDARD LVCMOS18} [get_ports led_ready]
set_property -dict {PACKAGE_PIN AN39 IOSTANDARD LVCMOS18} [get_ports led_busy]
set_property -dict {PACKAGE_PIN AR37 IOSTANDARD LVCMOS18} [get_ports led_done]
set_property -dict {PACKAGE_PIN AT37 IOSTANDARD LVCMOS18} [get_ports led_error]
set_false_path -from [get_ports uart_rxd]
set_false_path -to [get_ports {led_ready led_busy led_done led_error}]
