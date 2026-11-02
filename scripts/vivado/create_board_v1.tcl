# VC709 J1 board project. Not executed by portable functional regression.
# python scripts/vivado/fetch_vc709_preset.py
# vivado -mode batch -source scripts/vivado/create_board_v1.tcl -tclargs 2 16 1 project
# Arguments: P C use_divider_ip action(project|synth|impl). No forced timing waivers.
set root [file normalize [file join [file dirname [info script]] ../..]]
set p 2
set c 16
set use_divider_ip 1
set action project
foreach key {p c use_divider_ip action} value $argv {if {$value ne ""} {set $key $value}}
if {$p ni {2 4 8} || $c<16 || $c>256 || $c%16!=0} {error "Illegal P/C profile"}
if {$use_divider_ip ni {0 1} || $action ni {project synth impl}} {error "Illegal backend/action"}
set preset [file join $root boards vc709 vendor mig_j1.prj]
if {![file exists $preset]} {error "Fetch the official J1 preset with scripts/vivado/fetch_vc709_preset.py first"}
# Verify provenance in Python, including an existing local preset. No manual XML edits.
if {[catch {exec python [file join $root scripts vivado fetch_vc709_preset.py]} details]} {error $details}
set h [open $preset r];set xml [read $h];close $h
foreach token {<DataWidth>64</DataWidth> <TimePeriod>1250</TimePeriod> <InputClkFreq>200</InputClkFreq> <C0_S_AXI_DATA_WIDTH>512</C0_S_AXI_DATA_WIDTH> <C0_S_AXI_ID_WIDTH>1</C0_S_AXI_ID_WIDTH>} {
    if {[string first $token $xml]<0} {error "MIG preset incompatible with wrapper: $token"}
}
set build [file join $root build board_v1_p${p}_c${c}_div${use_divider_ip}]
create_project -force board_v1 $build -part xc7vx690tffg1761-2
set_property target_language Verilog [current_project]
create_ip -name mig_7series -vendor xilinx.com -library ip -version 4.2 -module_name design_1_mig_7series_1_0
set_property CONFIG.XML_INPUT_FILE $preset [get_ips design_1_mig_7series_1_0]
generate_target all [get_ips design_1_mig_7series_1_0]
if {$use_divider_ip} {
    source [file join $root scripts vivado create_divider_ip.tcl]
    chipds_create_divider_ip
}
set h [open [file join $root rtl_board filelist.f] r]
foreach line [split [read $h] \n] {
    set line [string trim $line]
    if {$line eq "" || [string match "#*" $line] || [string match "+*" $line]} {continue}
    add_files -norecurse [file join $root $line]
}
close $h
set_property file_type SystemVerilog [get_files *.v]
set_property include_dirs [list [file join $root rtl_v2]] [get_filesets sources_1]
set_property verilog_define [list V2_P=$p V2_C=$c V2_USE_DSP48E1=1 V2_USE_BRAM_IP=0] [get_filesets sources_1]
set_property generic USE_DIV_IP=$use_divider_ip [get_filesets sources_1]
set_property top vc709_top [get_filesets sources_1]
add_files -fileset constrs_1 [file join $root boards vc709 board_v1.xdc]
update_compile_order -fileset sources_1
report_ip_status -file [file join $build ip_status.rpt]
if {$action eq "project"} {puts "PROJECT_CREATED_ONLY (no synthesis/timing/board validation)";return}
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {error "Synthesis did not complete"}
open_run synth_1
report_utilization -file [file join $build utilization_synth.rpt]
report_drc -file [file join $build drc_synth.rpt]
if {$action eq "synth"} {puts "SYNTHESIS_COMPLETED (board/timing not yet accepted)";return}
close_design
launch_runs impl_1 -to_step route_design -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {error "Implementation did not complete"}
open_run impl_1
report_timing_summary -delay_type min_max -report_unconstrained -file [file join $build timing_routed.rpt]
report_utilization -file [file join $build utilization_routed.rpt]
report_drc -file [file join $build drc_routed.rpt]
redirect -file [file join $build check_timing.rpt] {check_timing -verbose}
foreach delay {max min} {
    set worst [get_timing_paths -delay_type $delay -max_paths 1]
    if {[llength $worst]==0 || [get_property SLACK $worst]<0} {error "Timing not closed ($delay); no bitstream written"}
}
if {[llength [get_drc_violations -filter {SEVERITY == Error}]]>0} {error "DRC errors; no bitstream written"}
write_checkpoint -force [file join $build vc709_top_routed.dcp]
write_bitstream -force [file join $build vc709_top.bit]
puts "BITSTREAM_WRITTEN; inspect reports and perform actual board acceptance separately"
