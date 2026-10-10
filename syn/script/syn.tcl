set hdlin_latch_always_async_set_reset true
set hdlin_auto_save_templates true
set hdlout_internal_busses true
set verilogout_single_bit false
set verilogout_no_tri true
set bus_inference_style {%s[%d]}
set bus_naming_style {%s[%d]}

# Set top level name

# Read verilog files
read_verilog { $RTL_PATH/config1.v    $RTL_PATH/Accelerator_top.v   $RTL_PATH/rst_sync.v   $RTL_PATH/Address_Router.v     $RTL_PATH/Controller.v     $RTL_PATH/DAA.v    $RTL_PATH/Digit_ACC.v    $RTL_PATH/digit_sparsity_detector.v    $RTL_PATH/Digit_Sparsity_Exploiting_Engine.v       $RTL_PATH/EAD_mux.v       $RTL_PATH/EDA_generator.v     $RTL_PATH/input_init_buffer.v       $RTL_PATH/Input_SRAM_wr_controller.v      $RTL_PATH/ITSB.v        $RTL_PATH/quantizer.v        $RTL_PATH/sram_combo_1024x128.v      $RTL_PATH/sram_combo_512x128.v       $RTL_PATH/sram_combo_512x64.v     $RTL_PATH/weight_init_buffer.v   $RTL_PATH/Weight_SRAM_controller.v  $RTL_PATH/DAA_ha.v}

set top_level Accelerator_top

list_design -show_file
current_design ${top_level}

check_design
link


source "MMMC.tcl"
source "DRV.tcl"

group {Digit_Sparsity_Exploiting_Engine0} -design_name DSEE -cell_name DSEE
group {input_init_buffer0 Input_SRAM_wr_controller0} -design_name INPUT -cell_name IP
group {Weight_SRAM_controller0 weight_init_buffer0} -design_name WEIGHT -cell_name W

compile_ultra

compile_ultra -only_design_rule -incremental

source "report.tcl"
write_sdc ${MAPPED_PATH}/Accelerator_top_ss.sdc
write -f ddc -hier -output ${MAPPED_PATH}/Accelerator_top_ss.ddc
write -f verilog -hier -output ${MAPPED_PATH}/Accelerator_top_mapped_ss.v


