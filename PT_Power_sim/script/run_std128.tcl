set power_enable_analysis TRUE
if {$power_enable_timing_analysis == false} { set_app_var power_enable_timing_analysis true } 
#set power_analysis_mode averaged

set_app_var multi_scenario_merged_error_log "error.log"

set power_analysis_mode time_based

set bus_inference_style {%s[%d]}
set bus_naming_style {%s[%d]}

set PT_ROOT_PATH  "/home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/PT_Power_sim"
set REPORT_PATH  $PT_ROOT_PATH/rpt

set_app_var search_path "/sec/pdk/tsmc/28n_HPC/SC/tcbn28hpcbwp12t30p140/Front_End/timing_power_noise/CCS/tcbn28hpcbwp12t30p140_100a   /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/macro  /NAS/cad/synopsys/syn/Q-2019.12-SP5-5/libraries/syn  /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/PR1/rc  /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/syn_setup/netlist"
set_app_var link_path "* tcbn28hpcbwp12t30p140ssg0p9v0c_ccs.db tcbn28hpcbwp12t30p140ssg0p9v0p9v0c_ccs.db dw_foundation.sldb ts1n28hpcuhdhvtb512x128m4sb_170b_ssg0p9v0c.db  ts1n28hpcuhdhvtb512x64m4sb_170b_ssg0p9v0c.db ts1n28hpcuhdhvtb1024x128m4sb_170b_ssg0p9v0c.db"
#set_app_var symbol_library [list generic.sdb]


set SDF_FILE /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/post_PR_sim/scr/FOCUS_PR_Feb9.sdf

read_verilog "/home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/post_PR_sim/scr/FOCUS_nopg_0209.v"


list_designs

set OCVM_PATH "/sec/pdk/tsmc/28n_HPC/SC/tcbn28hpcbwp12t30p140/Front_End/SBOCV/CCS/tcbn28hpcbwp12t30p140_100a"

current_design Accelerator_top

source $PT_ROOT_PATH/script/timing.tcl

read_parasitics -format SPEF postRoute_Cbest.spef
read_sdf $SDF_FILE
set_propagated_clock [all_clocks]

#read_ocvm $OCVM_PATH/ssg0p81v125c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ssg0p81v125c_hold_PV_PV_ccs.aocvm 
#read_ocvm $OCVM_PATH/ssg0p81v125c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ssg0p81v125c_setup_PV_PV_ccs.aocvm 

read_ocvm $OCVM_PATH/ssg0p81v125c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ssg0p81v125c_hold_PV_PV_ccs.aocvm 
read_ocvm $OCVM_PATH/ssg0p81v125c/clock_pv_data_pv/tcbn28hpcbwp12t30p140ssg0p81v125c_setup_PV_PV_ccs.aocvm 

link_design
# Are Constraints complete ?
# check_timing > $REPORT_PATH/check_timing.rpt
# set timing_report_unconstrained_paths true
# report_timing -exceptions all > $REPORT_PATH/check_timing.rpt

update_timing -full 

source $PT_ROOT_PATH/script/tb_power_std128.tcl

