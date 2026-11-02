# VC709 UG887 v1.6 tables 1-8, 1-16 and 1-19. DDR pins/timing are supplied
# exclusively by the official generated MIG core, not duplicated here.
set_property PACKAGE_PIN H19 [get_ports sys_clk_p]
set_property PACKAGE_PIN G18 [get_ports sys_clk_n]
set_property IOSTANDARD DIFF_SSTL15 [get_ports {sys_clk_p sys_clk_n}]
set_property PACKAGE_PIN AV40 [get_ports cpu_reset]
set_property PACKAGE_PIN AU33 [get_ports uart_rxd]
set_property PACKAGE_PIN AU36 [get_ports uart_txd]
set_property PACKAGE_PIN AR34 [get_ports uart_cts_n]
set_property PACKAGE_PIN AM39 [get_ports init_calib_complete]
set_property PACKAGE_PIN AN39 [get_ports led_busy]
set_property PACKAGE_PIN AR37 [get_ports led_done]
set_property PACKAGE_PIN AT37 [get_ports led_error]
set_property IOSTANDARD LVCMOS18 [get_ports {cpu_reset uart_rxd uart_txd uart_cts_n init_calib_complete led_busy led_done led_error}]
# MIG owns SYSCLK/ui_clk clock creation. Do not add a conflicting 100MHz clock.
# Asynchronous inputs: UART reaches only its two-flop synchronizer; the push
# button feeds only MIG's system-reset input. No internal data path is waived.
set_false_path -from [get_ports {uart_rxd cpu_reset}]
# Serial TX and indicator outputs have no external synchronous capture clock.
set_false_path -to [get_ports {uart_txd uart_cts_n init_calib_complete led_busy led_done led_error}]
