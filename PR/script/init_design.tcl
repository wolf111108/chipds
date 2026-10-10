#Design import

setDesignMode -process 28

set ROOT_PATH  /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/PR1
set STDCEL_LIB_PATH  /sec/pdk/tsmc/28n_HPC/SC/tcbn28hpcbwp12t30p140/Front_End/timing_power_noise/CCS/tcbn28hpcbwp12t30p140_100a  
set SRAM_LIB_PATH  /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/macro

setAnalysisMode -analysisType onChipVariation -aocv true -cppr both
set timing_aocv_analysis_mode separate_data_clock
set timing_enable_aocv_slack_based true
set timing_aocv_slack_threshold 0.0

#set init_verilog ../syn_600M/netlist/Accelerator_top_mapped_ss.v
set init_verilog ../syn_setup/netlist/Accelerator_top_mapped_ss.v
set init_top_cell Accelerator_top
set init_lef_file {  /home/zhyzhao/Desktop/lib/tcbn28hpcbwp12t30p140_10lm5X2Y2R.lef   ../../../../sram/ts1n28hpcuhdhvtb1024x128m4sb_170b/LEF/ts1n28hpcuhdhvtb1024x128m4sb_170b.lef ../../../../sram/ts1n28hpcuhdhvtb512x128m4sb_170b/LEF/ts1n28hpcuhdhvtb512x128m4sb_170b.lef ../../../../sram/ts1n28hpcuhdhvtb512x64m4sb_170b/LEF/ts1n28hpcuhdhvtb512x64m4sb_170b.lef }

# create_library_set -name BASE -timing [list $STDCEL_LIB_PATH/tcbn28hpcbwp12t30p140ff0p99v0c_ccs.lib $SRAM_LIB_PATH/ts1n28hpcuhdhvtb512x64m4sb_170b_ff0p99v0c.lib  $SRAM_LIB_PATH/ts1n28hpcuhdhvtb512x128m4sb_170b_ff0p99v0c.lib  $SRAM_LIB_PATH/ts1n28hpcuhdhvtb1024x128m4sb_170b_ff0p99v0c.lib]


set init_io_file io/Accelerator.io
set init_pwr_net CVDD
set init_gnd_net CVSS
set init_mmmc_file Jan20.view
init_design

reset_path_group

set designBoundx 160
set designBoundy 240

setIoFlowFlag 0
floorPlan -site core12T -d 1000.02 2100.0 $designBoundx $designBoundy $designBoundx $designBoundy
uiSetTool select
getIoFlowFlag
fit

loadIoFile io/Accelerator.io

source ./script/placeMem.tcl
placeMem 0 20 0 4
addHaloToBlock {2 2 2 2} -allBlock
createPlaceBlockage -allMacro

addWellTap -cell TAPCELLBWP12T30P140 -cellInterval 30 -fixedGap -skipRow 1 -prefix WELLTAP
addWellTap -cell TAPCELLBWP12T30P140 -cellInterval 30 -fixedGap -inRowOffset 15 -startRowNum 2 -skipRow 1 -prefix WELLTAP 

setEndCapMode -reset
setEndCapMode -leftEdge TAPCELLBWP12T30P140
setEndCapMode -rightEdge TAPCELLBWP12T30P140
setEndCapMode -topEdge DCAPBWP12T30P140
setEndCapMode -bottomEdge DCAPBWP12T30P140

setEndCapMode -leftBottomCorner TAPCELLBWP12T30P140
setEndCapMode -leftTopCorner TAPCELLBWP12T30P140
setEndCapMode -rightBottomCorner TAPCELLBWP12T30P140
setEndCapMode -rightTopCorner TAPCELLBWP12T30P140

setEndCapMode -leftBottomEdge TAPCELLBWP12T30P140
setEndCapMode -leftTopEdge TAPCELLBWP12T30P140
setEndCapMode -rightBottomEdge TAPCELLBWP12T30P140
setEndCapMode -rightTopEdge TAPCELLBWP12T30P140
addEndCap -prefix ENDCAP 

addRoutingHalo -space 2 -top M2 -bottom M1 -allBlocks





