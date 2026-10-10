source /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/PR1/script/Place.tcl
source /home/zhyzhao/Desktop/FOCUS/accelerator_ppDAA/PR1/script/CTS.tcl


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

timeDesign -postRoute -pathReports -drvReports -slackReports -numPaths 50 -prefix postRoute -outDir rpt
timeDesign -postRoute -hold -pathReports -slackReports -numPaths 50 -prefix hold_postRoute -outDir rpt

optDesign -postRoute -setup -hold
ecoRoute -fix_drc

ecoRoute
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

