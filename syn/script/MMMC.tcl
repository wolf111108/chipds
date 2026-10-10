set timing_pocvm_enable_analysis true

create_scenario ssg0p81v125c
set_operating_conditions -analysis_type on_chip_variation -max ssg0p81v125c -library tcbn28hpcbwp12t30p140ssg0p81v125c_ccs
set_tlu_plus_files -max_tluplus $TLUP_PATH/28hpc_typical.tlup -tech2itf_map $TLUP_PATH/starrcxt_mapping
source "timing.tcl"
read_ocvm -min $OCVM_PATH/ssg0p81v125c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ssg0p81v125c_hold_PV_PV_ccs.aocvm 
read_ocvm -max $OCVM_PATH/ssg0p81v125c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ssg0p81v125c_setup_PV_PV_ccs.aocvm 

create_scenario ssg0p81vm40c
set_operating_conditions -analysis_type on_chip_variation -max ssg0p81vm40c -library tcbn28hpcbwp12t30p140ssg0p81vm40c_ccs
set_tlu_plus_files -max_tluplus $TLUP_PATH/28hpc_typical.tlup -tech2itf_map $TLUP_PATH/starrcxt_mapping
source "timing.tcl"
read_ocvm -min $OCVM_PATH/ssg0p81vm40c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ssg0p81vm40c_hold_PV_PV_ccs.aocvm 
read_ocvm -max $OCVM_PATH/ssg0p81vm40c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ssg0p81vm40c_setup_PV_PV_ccs.aocvm

create_scenario ff0p99v0c
set_operating_conditions -analysis_type on_chip_variation -max ff0p99v0c -library tcbn28hpcbwp12t30p140ff0p99v0c_ccs
set_tlu_plus_files -max_tluplus $TLUP_PATH/28hpc_typical.tlup -tech2itf_map $TLUP_PATH/starrcxt_mapping
source "timing.tcl"
read_ocvm $OCVM_PATH/ff0p99v0c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ff0p99v0c_hold_PV_PV_ccs.aocvm 


create_scenario ff0p99v125c
set_operating_conditions -analysis_type on_chip_variation -max ff0p99v125c -library tcbn28hpcbwp12t30p140ff0p99v125c_ccs
set_tlu_plus_files -max_tluplus $TLUP_PATH/28hpc_typical.tlup -tech2itf_map $TLUP_PATH/starrcxt_mapping
source "timing.tcl"
read_ocvm $OCVM_PATH/ff0p99v125c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ff0p99v125c_hold_PV_PV_ccs.aocvm 

set_scenario_option -scenarios {ff0p99v0c ff0p99v125c} -hold true -setup false
set_scenario_option -scenarios {ssg0p81v125c ssg0p81vm40c} -hold true -setup true
echo "MMMC setting finished"

set_active_scenarios {ssg0p81v125c ssg0p81vm40c ff0p99v0c ff0p99v125c}

report_scenarios
