set_attribute hdl_search_path {.}
set_attribute lib_search_path {.}
set_attribute library [list /sec/pdk/tsmc/28n_HPC/SC/tcbn28hpcbwp12t30p140lvt/Front_End/timing_power_noise/CCS/tcbn28hpcbwp12t30p140lvt_100a/tcbn28hpcbwp12t30p140lvtffg0p99v125c_ccs.lib]
set_attribute information_level 6

set myFiles [list /home/zhyzhao/Desktop/FOCUS/Multiplier_area_analysis/12b_multiplier/RTL/MUL_12b.v]

set basename MUL_12b
set runname BIT12MUL
set myPeriod_ps 1000000
set runpath /home/zhyzhao/Desktop/FOCUS/Multiplier_area_analysis/12b_multiplier/RC/

set myClk clk

read_hdl ${myFiles}
elaborate ${basename}

set clock [define_clock -period ${myPeriod_ps} -name ${myClk} [clock_ports]]

dc::set_clock_transition 0.4 $myClk

check_design -unresolved
report timing -lint

synthesize -to_mapped

report timing >  ./12b_multiplier/RC/${basename}_${runname}_timing.rep
report gates > ./12b_multiplier/RC/${basename}_${runname}_cell.rep
report power > ./12b_multiplier/RC/${basename}_${runname}_power.rep

write_hdl -mapped > ./12b_multiplier/RC/${basename}_${runname}.v
write_sdc > ./12b_multiplier/RC/${basename}_${runname}.sdc
