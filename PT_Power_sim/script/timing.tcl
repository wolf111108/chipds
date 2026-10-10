set clk_name clk_1G
create_clock -period 6.25 [get_ports $clk_name]
set intf_clk_name clk_200M
create_clock -period 2000 [get_ports $intf_clk_name]

# Don't optimize logic crossing clock domain
set_false_path -from [get_clocks $clk_name] -to [get_clocks $intf_clk_name]
set_false_path -from [get_clocks $intf_clk_name] -to [get_clocks $clk_name]

set_false_path -from rst_sync0/sync_rst_n_r_reg[2]/CP
# virtual clock
create_clock -period 4 -name V_Clk;  

set_clock_uncertainty -setup 0.03 [get_clocks $clk_name]
set_clock_uncertainty -setup 0.03 [get_clocks $intf_clk_name]


set_clock_latency -max 0.15 [get_clocks $clk_name]
set_clock_latency -source -max 0.05 [get_clocks $clk_name]
set_clock_transition -max 0.03 [get_clocks $clk_name]


set_clock_latency -max 0.15 [get_clocks $intf_clk_name]
set_clock_latency -source -max 0.05 [get_clocks $intf_clk_name]
set_clock_transition -max 0.03 [get_clocks $intf_clk_name]
# set_wire_load_model -name "TSMC512K_Lowk_Conservative" -library 

set ALL_INP_EXC_CLK [remove_from_collection [all_inputs] [get_ports {clk_1G clk_200M}]]

# set_load [load_of $TARGET_LIB/DFCNQD1BWP12T30P140/Q] [all_outputs]
# set_driving_cell -library $TARGET_LIB -lib_cell DFCNQD1BWP12T30P140 -pin Q $ALL_INP_EXC_CLK

set clk2Q_MAX 0.1
set clk2Q_MIN 0.05

set SRAM_CELL_LIST {input_SRAM0/Input_SRAM_0/* input_SRAM1/Input_SRAM_0/*  Weight_SRAM_model0/Weight_SRAM_0/*  Weight_SRAM_model1/Weight_SRAM_0/*  Weight_SRAM_model2/Weight_SRAM_0/* Weight_SRAM_model3/Weight_SRAM_0/*  Weight_SRAM_model4/Weight_SRAM_0/*  Weight_SRAM_model5/Weight_SRAM_0/*  Weight_SRAM_model6/Weight_SRAM_0/* Weight_SRAM_model7/Weight_SRAM_0/*  EDA_SRAM0/EDA_SRAM_0/*    EDA_SRAM1/EDA_SRAM_0/* }

set SRAM_readin_pins {input_SRAM0/Input_SRAM_0/CLK input_SRAM1/Input_SRAM_0/CLK  Weight_SRAM_model0/Weight_SRAM_0/CLK  Weight_SRAM_model1/Weight_SRAM_0/CLK  Weight_SRAM_model2/Weight_SRAM_0/CLK  Weight_SRAM_model3/Weight_SRAM_0/CLK  Weight_SRAM_model4/Weight_SRAM_0/CLK  Weight_SRAM_model5/Weight_SRAM_0/CLK  Weight_SRAM_model6/Weight_SRAM_0/CLK  Weight_SRAM_model7/Weight_SRAM_0/CLK   EDA_SRAM0/EDA_SRAM_0/CLK   EDA_SRAM1/EDA_SRAM_0/CLK }

set SRAM_D_pin { input_SRAM0/Input_SRAM_0/D[*] input_SRAM1/Input_SRAM_0/D[*] Weight_SRAM_model0/Weight_SRAM_0/D[*]  Weight_SRAM_model1/Weight_SRAM_0/D[*]   Weight_SRAM_model2/Weight_SRAM_0/D[*]  Weight_SRAM_model3/Weight_SRAM_0/D[*] 
 Weight_SRAM_model4/Weight_SRAM_0/D[*]  Weight_SRAM_model5/Weight_SRAM_0/D[*]  Weight_SRAM_model6/Weight_SRAM_0/D[*]   Weight_SRAM_model7/Weight_SRAM_0/D[*]  }
set hold_1_D_pin { EDA_SRAM0/EDA_SRAM_0/D[*]  EDA_SRAM1/EDA_SRAM_0/D[*] EDA_SRAM0/EDA_SRAM_0/A[*]  EDA_SRAM1/EDA_SRAM_0/A[*] input_SRAM0/Input_SRAM_0/A[*] input_SRAM1/Input_SRAM_0/A[*] Weight_SRAM_model0/Weight_SRAM_0/A[*]  Weight_SRAM_model1/Weight_SRAM_0/A[*]   Weight_SRAM_model2/Weight_SRAM_0/A[*]  Weight_SRAM_model3/Weight_SRAM_0/A[*] Weight_SRAM_model4/Weight_SRAM_0/A[*]  Weight_SRAM_model5/Weight_SRAM_0/A[*]  Weight_SRAM_model6/Weight_SRAM_0/A[*]   Weight_SRAM_model7/Weight_SRAM_0/A[*] }

group_path -name INPUTS -from $ALL_INP_EXC_CLK
group_path -name OUTPUS -to [all_outputs]
group_path -name SRAM_OUTPUT -from $SRAM_readin_pins
group_path -name clk_1G -to {clk_1G} -weight 5
group_path -name SRAM_D -to $SRAM_D_pin

set_multicycle_path -hold 2 -to $SRAM_D_pin
set_multicycle_path -hold 1 -to $hold_1_D_pin
set_multicycle_path -setup 2 -from $SRAM_readin_pins
set_multicycle_path -hold 1 -from $SRAM_readin_pins



