# Author: wolf111108
# EN: Single-clock VC709 out-of-context timing budget at the core interface.
# 中文：VC709 矩阵核心单时钟 OOC 时序预算，端口预算沿用旧设计。
create_clock -name core_clk -period 5.000 [get_ports clk]
set_clock_uncertainty 0.200 [get_clocks core_clk]
set data_inputs [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_input_delay  -clock core_clk -max 1.000 $data_inputs
set_input_delay  -clock core_clk -min 0.000 $data_inputs
set_output_delay -clock core_clk -max 1.000 [all_outputs]
set_output_delay -clock core_clk -min 0.000 [all_outputs]

set_property HD.CLK_SRC BUFGCTRL_X0Y16 [get_ports clk]
