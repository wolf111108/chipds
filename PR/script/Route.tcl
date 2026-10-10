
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

setNanoRouteMode -routeWithEco true

ecoRoute -fix_drc
timeDesign -postRoute -pathReports -drvReports -slackReports -numPaths 50 -prefix postRoute -outDir rpt
timeDesign -postRoute -hold -pathReports -slackReports -numPaths 50 -prefix hold_postRoute -outDir rpt

optDesign -postRoute -setup -hold

# setExtractRCMode -engine postRoute -effortLevel high
# extractRC -outfile final.cap
# rcOut -spef final.spef
setExtractRCMode -engine postRoute 
extractRC -outfile ./rc/postRoute.cap 
rcOut -spef ./rc/postRoute_Cworst_T.spef -rc_corner Cworst_T
rcOut -spef ./rc/postRoute_Cworst.spef -rc_corner Cworst
rcOut -spef ./rc/postRoute_Rcworst.spef -rc_corner Rcworst
rcOut -spef ./rc/postRoute_Rcworst_T.spef -rc_corner Rcworst_T
rcOut -spef ./rc/postRoute_Cbest.spef -rc_corner Cbest
rcOut -spef ./rc/postRoute_Rcbest.spef -rc_corner Rcbest

spefIn ./rc/postRoute_Cworst_T.spef -rc_corner Cworst_T
spefIn ./rc/postRoute_Cworst.spef -rc_corner Cworst
spefIn ./rc/postRoute_Rcworst.spef -rc_corner Rcworst
spefIn ./rc/postRoute_Rcworst_T.spef -rc_corner Rcworst_T
spefIn ./rc/postRoute_Cbest.spef -rc_corner Cbest
spefIn ./rc/postRoute_Rcbest.spef -rc_corner Rcbest
#save
saveDesign save/step6_route

#Add filler
#addFiller -cell DCAPBWP12T30P140 DCAP8BWP12T30P140 DCAP64BWP12T30P140 DCAP4BWP12T30P140 DCAP32BWP12T30P140 DCAP16BWP12T30P140 -prefix DECAP -doDRC -fitGap
addFiller -cell FILL64BWP12T30P140 FILL32BWP12T30P140 FILL16BWP12T30P140 FILL8BWP12T30P140 FILL4BWP12T30P140 FILL3BWP12T30P140  FILL2BWP12T30P140 -prefix FILLER -doDRC -fitGap

#delete all DECAP
#dbset [dbget -p [dbget top.insts.pStatus -p placed].name DECAP*].pStatus unplaced

#Verify 
verifyConnectivity -type all -error 1000 -warning 50
verifyGeometry

#=============================================================
# Write
#=============================================================
# Write SDF
write_sdf  ./post_result/FOCUS.sdf

# Save Netlist
#saveNetlist -includePowerGround -excludeLeafCell ./post_result/FOCUS_post.v
saveNetlist -includePowerGround -phys -excludeLeafCell -excludeCellInst { FILL64BWP12T30P140 FILL32BWP12T30P140 FILL16BWP12T30P140 FILL8BWP12T30P140 FILL4BWP12T30P140 FILL3BWP12T30P140  FILL2BWP12T30P140 TAPCELLBWP12T30P140 } ./post_result/FOCUS_post_0215.v

saveNetlist -excludeLeafCell -excludeTopCellPGPort {CVSS CVDD} ./post_result/FOCUS_nopg_0209.v


set gds_lib { /sec/pdk/tsmc/28n_HPC/SC/tcbn28hpcbwp12t30p140/Back_End/gds/tcbn28hpcbwp12t30p140_100a/tcbn28hpcbwp12t30p140.gds  /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/Calibre/sram_gds/sram512x64.gds  /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/Calibre/sram_gds/sram512x128.gds  /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/Calibre/sram_gds/sram1024x128.gds}

set gds_map /home/zhyzhao/Desktop/lib/5X2Y2RDRC/gds2_5X2Y2R.map
streamOut ./post_result/FOCUS_Feb15.gds -mapFile $gds_map -units 2000 -mode ALL


