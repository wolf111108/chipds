set upf_create_implicit_supply_sets false

create_power_domain PD_TOP
create_power_domain PD_DAA -elements {DAA0 DAA1 DAA2 DAA3 DAA4 DAA5 DAA6 DAA7 DAA8 DAA9 DAA10 DAA11 DAA12 DAA13 DAA14 DAA15}
create_power_domain PD_SRAM -elements {input_SRAM0/Input_SRAM_0  input_SRAM1/Input_SRAM_0  Weight_SRAM_model0/Weight_SRAM_0  Weight_SRAM_model1/Weight_SRAM_0  Weight_SRAM_model2/Weight_SRAM_0 Weight_SRAM_model3/Weight_SRAM_0  Weight_SRAM_model4/Weight_SRAM_0  Weight_SRAM_model5/Weight_SRAM_0  Weight_SRAM_model6/Weight_SRAM_0  Weight_SRAM_model7/Weight_SRAM_0   EDA_SRAM0/EDA_SRAM_0    EDA_SRAM1/EDA_SRAM_0 }
create_power_domain PD_DSEE -elements { Digit_Sparsity_Exploiting_Engine0 } 

create_supply_port VDD -domain PD_TOP -direction in
create_supply_port VDD_DAA 
create_supply_port VDD_SRAM 
create_supply_port VDD_DSEE 
create_supply_port VSS -domain PD_TOP -direction in
create_supply_port VSS_DAA
create_supply_port VSS_SRAM
create_supply_port VSS_DSEE
create_supply_port NVSS
create_supply_port NVDD

create_supply_net VN_TOP -domain PD_TOP
connect_supply_net VN_TOP -ports {VDD}
create_supply_net VN_DAA -domain PD_DAA
connect_supply_net VN_DAA -ports {VDD_DAA}
create_supply_net VN_SRAM -domain PD_SRAM
connect_supply_net VN_SRAM -ports {VDD_SRAM}
create_supply_net VN_DSEE -domain PD_DSEE
connect_supply_net VN_DSEE -ports {VDD_DSEE}

create_supply_net GN_TOP -domain PD_TOP
create_supply_net GN_DAA -domain PD_DAA 
create_supply_net GN_SRAM -domain PD_SRAM 
create_supply_net GN_DSEE -domain PD_DSEE 

connect_supply_net GN_TOP -ports {VSS}
connect_supply_net GN_DAA -ports {VSS_DAA}
connect_supply_net GN_SRAM -ports {VSS_SRAM}
connect_supply_net GN_DSEE -ports {VSS_DSEE}

set_domain_supply_net PD_TOP -primary_power_net VN_TOP -primary_ground_net GN_TOP
set_domain_supply_net PD_DAA -primary_power_net VN_DAA -primary_ground_net GN_DAA
set_domain_supply_net PD_SRAM -primary_power_net VN_SRAM -primary_ground_net GN_SRAM
set_domain_supply_net PD_DSEE -primary_power_net VN_DSEE -primary_ground_net GN_DSEE

set_voltage 0.81 -object_list { VN_TOP VN_DAA VN_SRAM VN_DSEE }
set_voltage 0 -object_list { GN_TOP GN_DAA GN_SRAM GN_DSEE }
