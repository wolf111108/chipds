#Open innovus
# module load cadence/innovus/1614_000
# innovus -cpus 16

# {{
set DSEE_REG [dbget top.insts.name Digit_Sparsity_Exploiting_Engine0/*]
set DAA_REG [dbget top.insts.name DAA*/*]
group_path -name DSEE2DAA -from $DSEE_REG -to $DAA_REG
setPathGroupOptions DSEE2DAA -effortLevel high -targetSlack 0.5

addHaloToBlock {2 2 2 2} -allBlock
#}}

timeDesign -preplace -pathReports -drvReports -slackReports -expandedViews -expandReg2Reg -numPaths 50 -prefix preplace -outDir rpt
timeDesign -preplace -hold -pathReports -slackReports -expandedViews -expandReg2Reg -numPaths 50 -prefix hold_preplace -outDir rpt

# place
place_opt_design

#save
saveDesign save/step4_place.enc

optDesign -preCTS -setup
optDesign -preCTS -drv
# CTS

add_ndr -name CTS_2W1S -width {M4:M5 0.4}
add_ndr -name CTS_2W2S -spacing {M7:M8 0.4} -width {M7:M8 0.4}

create_route_type -name leaf_rule -non_default_rule CTS_2W1S -top_preferred_layer M5 -bottom_preferred_layer M4
create_route_type -name trunk_rule -non_default_rule CTS_2W2S -top_preferred_layer M8 -shield_net CVSS -bottom_preferred_layer M7 -bottom_shield_layer M7
create_route_type -name top_rule -non_default_rule CTS_2W2S -top_preferred_layer M8 -bottom_preferred_layer M7 -shield_net CVSS

set_ccopt_property -net_type leaf -route_type leaf_rule
set_ccopt_property -net_type trunk -route_type trunk_rule
set_ccopt_property -net_type top  -route_type top_rule

set_ccopt_property -net_type trunk target_max_trans 50ps
set_ccopt_property -net_type leaf target_max_trans 20ps

set_ccopt_property buffer_cells { BUFFD16BWP12T30P140 BUFFD12BWP12T30P140 BUFFD8BWP12T30P140 BUFFD6BWP12T30P140 BUFFD4BWP12T30P140 BUFFD3BWP12T30P140 BUFFD2BWP12T30P140 BUFFD1BWP12T30P140}

set_ccopt_property inverter_cells { INVD18BWP12T30P140 INVD16BWP12T30P140 INVD15BWP12T30P140 INVD12BWP12T30P140 INVD9BWP12T30P140 INVD8BWP12T30P140 INVD6BWP12T30P140 INVD4BWP12T30P140 INVD3BWP12T30P140 INVD2P3BWP12T30P140 INVD2BWP12T30P140 INVD1P75BWP12T30P140 INVD1P25BWP12T30P140 INVD1BWP12T30P140}

set_ccopt_property clock_gating_cells { CKLNQD8BWP12T30P140 CKLNQD6BWP12T30P140 CKLNQD4BWP12T30P140 CKLNQD3BWP12T30P140 CKLNQD2BWP12T30P140 CKLNQD20BWP12T30P140 CKLNQD1BWP12T30P140 CKLNQD16BWP12T30P140 CKLNQD12BWP12T30P140 }

set_ccopt_property use_inverters true

create_ccopt_skew_group -name SRAM -sinks [dbget top.insts.instTerms.name *SRAM*/*/CLK] -target_insertion_delay 0.04

set_ccopt_property sink_type ignore -pin EDA_SRAM0/EDA_SRAM_0/CLK
set_ccopt_property sink_type ignore -pin Weight_SRAM_model0/Weight_SRAM_0/CLK
set_ccopt_property sink_type ignore -pin Weight_SRAM_model7/Weight_SRAM_0/CLK
set_ccopt_property sink_type ignore -pin Weight_SRAM_model6/Weight_SRAM_0/CLK 
set_ccopt_property sink_type ignore -pin Weight_SRAM_model5/Weight_SRAM_0/CLK
set_ccopt_property sink_type ignore -pin Weight_SRAM_model4/Weight_SRAM_0/CLK 
set_ccopt_property sink_type ignore -pin Weight_SRAM_model3/Weight_SRAM_0/CLK 
set_ccopt_property sink_type ignore -pin Weight_SRAM_model2/Weight_SRAM_0/CLK 
set_ccopt_property sink_type ignore -pin Weight_SRAM_model1/Weight_SRAM_0/CLK 
set_ccopt_property sink_type ignore -pin EDA_SRAM1/EDA_SRAM_0/CLK
set_ccopt_property sink_type ignore -pin input_SRAM0/Input_SRAM_0/CLK
set_ccopt_property sink_type ignore -pin input_SRAM1/Input_SRAM_0/CLK
#set_ccopt_property insertion_delay -pin [dbget top.insts.instTerms.name Weight_SRAM_controller0/weight_SRAM_wr_data_sync_reg[*]/Q] 0.1

create_ccopt_clock_tree_spec -file cts.spec
source ./cts.spec
ccopt_design -cts
optDesign -postCTS

optDesign -postCTS -hold
timeDesign -postCTS -pathReports -drvReports -slackReports -numPaths 50 -prefix postCTS -outDir rpt
timeDesign -postCTS -hold -pathReports -slackReports -numPaths 50 -prefix hold_postCTS -outDir rpt

generateRCFactor -preroute true -outputFile preroute_rcfact.tcl
source preroute_rcfact.tcl

# setExtractRCMode -engine preRoute 
# extractRC -outfile ./rc/preRoute.cap
# rcOut -spef ./rc/preRoute.spef

#save
saveDesign save/step5_cts.enc

#{{

# multicut optimization
setNanoRouteMode -drouteUseMultiCutViaEffort high
setNanoRouteMode -routeReserveSpaceForMultiCut true
setNanoRouteMode -droutePostRouteSwapViaPriority nonCriticalNetOnly
setNanoRouteMode -droutePostRouteSwapVia multiCut

setDelayCalMode -SIAware true 

setNanoRouteMode -drouteFixAntenna true -routeAntennaCellName ANTENNABWP12T30P140 -routeInsertAntennaDiode true

setNanoRouteMode -drouteMinSlackForWireOptimization 0.1
setNanoRouteMode -droutePostRouteSpreadWire true

# advanced search repair
setNanoRouteMode -drouteExpAdvancedSearchFix true
setNanoRouteMode -drouteEndIteration 20

# Nano Route
routeDesign -globalDetail  

#}}
optDesign -postRoute -setup -hold

timeDesign -postRoute -pathReports -drvReports -slackReports -numPaths 50 -prefix power2_postRoute -outDir rpt
timeDesign -postRoute -hold -pathReports -slackReports -numPaths 50 -prefix power2_postRoute -outDir rpt




