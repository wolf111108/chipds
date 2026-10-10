#Open innovus
# module load cadence/innovus/1614_000
# innovus -cpus 16
addHaloToBlock {2 2 2 2} -allBlock

timeDesign -preplace -pathReports -drvReports -slackReports -expandedViews -expandReg2Reg -numPaths 50 -prefix preplace -outDir rpt
timeDesign -preplace -hold -pathReports -slackReports -expandedViews -expandReg2Reg -numPaths 50 -prefix hold_preplace -outDir rpt

# place
place_opt_design

optDesign -preCTS -setup
optDesign -preCTS -setup

# CTS

add_ndr -name CTS_2W1S -width {M4:M5 0.4}
add_ndr -name CTS_2W2S -spacing {M7:M8 0.4} -width {M7:M8 0.4}

create_route_type -name leaf_rule -non_default_rule CTS_2W1S -top_preferred_layer M5 -bottom_preferred_layer M4
create_route_type -name trunk_rule -non_default_rule CTS_2W2S -top_preferred_layer M8 -shield_net CVSS -bottom_preferred_layer M7 -bottom_shield_layer M7
create_route_type -name top_rule -non_default_rule CTS_2W2S -top_preferred_layer M8 -bottom_preferred_layer M7 -shield_net CVSS 

set_ccopt_property -net_type leaf -route_type leaf_rule
set_ccopt_property -net_type trunk -route_type trunk_rule

set_ccopt_property -net_type trunk target_max_trans 100ps
set_ccopt_property -net_type leaf target_max_trans 60ps

set_ccopt_property use_inverters true

create_ccopt_clock_tree_spec -file cts.spec
source ./cts.spec
ccopt_design

optDesign -postCTS -setup
optDesign -postCTS -hold
timeDesign -postCTS -pathReports -drvReports -slackReports -numPaths 50 -prefix postCTS -outDir rpt
timeDesign -postCTS -hold -pathReports -slackReports -numPaths 50 -prefix hold_postCTS -outDir rpt

# setExtractRCMode -engine preRoute 
# extractRC -outfile ./rc/preRoute.cap
# rcOut -spef ./rc/preRoute.spef

#save
saveDesign save/step5_cts



