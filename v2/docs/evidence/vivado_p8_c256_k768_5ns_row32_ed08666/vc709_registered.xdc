# Fixed 200 MHz differential SYSCLK from boards/vc709/board_v1.xdc.
set_property PACKAGE_PIN H19 [get_ports sys_clk_p]
set_property PACKAGE_PIN G18 [get_ports sys_clk_n]
set_property IOSTANDARD DIFF_SSTL15 [get_ports {sys_clk_p sys_clk_n}]
create_clock -name core_clk -period 5.000 [get_ports sys_clk_p]
set_clock_uncertainty 0.200 [get_clocks core_clk]
# The LED is the only data pad; it has no synchronous external receiver.
set_property PACKAGE_PIN AN39 [get_ports led_observe]
set_property IOSTANDARD LVCMOS18 [get_ports led_observe]
set_false_path -to [get_ports led_observe]

