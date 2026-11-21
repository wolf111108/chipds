create_clock -name dse_clk -period 5.000 [get_ports clk]
set_clock_uncertainty 0.200 [get_clocks dse_clk]
set data_inputs [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_input_delay -clock dse_clk -max 1.000 $data_inputs
set_input_delay -clock dse_clk -min 0.000 $data_inputs
set_output_delay -clock dse_clk -max 1.000 [all_outputs]
set_output_delay -clock dse_clk -min 0.000 [all_outputs]
