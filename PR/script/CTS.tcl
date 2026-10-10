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

#foreach sink_point [dbget top.insts.instTerms.name Weight_SRAM_controller0/weight_SRAM_wr_data_sync_reg[*]/CP] {
#	set_ccopt_property insertion_delay -pin $sink_point 0.1
#}

#foreach sink_point [dbget top.insts.instTerms.name *SRAM*/*/CLK] {
#	set_ccopt_property insertion_delay -pin $sink_point -0.1
#}

#foreach sink_point [dbget top.insts.name Weight_SRAM_controller0/weight_SRAM_wr_data_sync_reg[*]] {
#	selectInst $sink_point
#}

#foreach sink_point [dbget top.insts.instTerms.name Weight_SRAM_controller0/weight_SRAM_wr_data_sync_reg[*]/CP] {
#	set_ccopt_property sink_type exclude -pin $sink_point 
#}


#foreach sink_point [dbget top.insts.instTerms.name *SRAM*/*/CLK] {
#	set_ccopt_property sink_type exclude -pin $sink_point
#}

foreach sink_point [dbget top.insts.instTerms.name *SRAM*/*/CLK] {
	set_ccopt_property sink_type ignore -pin $sink_point
}

create_ccopt_clock_tree_spec -file cts.spec
source ./cts.spec
ccopt_design -cts
optDesign -postCTS

set_interactive_constraint_mode [all_constraint_modes -active]
reset_clock_latency *
reset_propagated_clock *
set_propagated_clock [all_clocks]

setOptMode -fixHoldAllowOverlap auto -fixHoldAllowResizing true \
	 	   -fixHoldOnExcludedClockNets false -holdFixingCells {BUFFD3BWP12T30P140 BUFFD2BWP12T30P140 BUFFD1BWP12T30P140} \
		   -holdTargetSlack 0 -ignorePathGroupsForHold [list in2reg reg2out] \
		   -reclaimArea default -setupTargetSlack 0.04 \
		   -postRouteAreaReclaim holdAndSetupAware

optDesign -postCTS -hold

# choose a group of insts

#foreach sink_point [dbget top.insts.name Weight_SRAM_controller0/weight_SRAM_wr_data_sync_reg[*]] {
#	selectInst $sink_point
#}

#trace the physical farthest clock path
#ctd_trace -from [lindex [get_ccopt_skew_group_path -skew_group {clk_1G/ss} -longest] 0] -to [lindex [get_ccopt_skew_group_path -skew_group {clk_1G/ss} -longest] end] -color red
#ctd_trace -from [lindex [get_ccopt_skew_group_path -skew_group {SRAM} -longest] 0] -to [lindex [get_ccopt_skew_group_path -skew_group {SRAM} -longest] end] -color red

# [dbGet top.insts.name  Weight_SRAM_controller0/weight_SRAM_wr_data_sync_reg[*]]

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

#ECO
#setEcoMode -honorFixedNetWire false 
#setEcoMode -honorFixedStatus false
#ecoDeleteRepeater -invPair {{CTS_ccl_inv_38489 CTS_ccl_inv_38492} { CTS_ccl_inv_38490 CTS_ccl_inv_38492}}
#ecoDeleteRepeater -invPair {{CTS_cpc_drv_inv_38649 CTS_cpc_drv_inv_38648}}
#setEcoMode -honorFixedNetWire true 
#setEcoMode -honorFixedStatus true

