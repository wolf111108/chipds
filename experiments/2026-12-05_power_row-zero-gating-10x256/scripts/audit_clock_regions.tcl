# Author: wolf111108
# EN: Audit active clock regions and CE gating coverage on a routed 10x256 checkpoint.
# 中文：审计已布线检查点的活跃时钟区数量与寄存器/DSP 时钟使能连接情况。

set dcp [lindex $argv 0]
set out_report [lindex $argv 1]
open_checkpoint $dcp

set lines {}
proc emit {s} {
    upvar 1 lines lines
    puts $s
    lappend lines $s
}

array set all_cnt {}; array set dut_cnt {}
foreach cr [get_clock_regions] { set all_cnt($cr) 0; set dut_cnt($cr) 0 }
foreach cell [get_cells -hierarchical -filter {PRIMITIVE_LEVEL == LEAF}] {
    set site [get_property -quiet SITE $cell]
    if {$site eq ""} continue
    set cr [get_property -quiet CLOCK_REGION [get_sites -quiet $site]]
    if {$cr eq ""} continue
    incr all_cnt($cr)
    if {[string match "u_dut/*" [get_property NAME $cell]]} {
        incr dut_cnt($cr)
    }
}
set active_all 0; set active_dut 0
foreach cr [lsort -dictionary [get_clock_regions]] {
    if {$all_cnt($cr) > 0} { incr active_all }
    if {$dut_cnt($cr) > 0} { incr active_dut }
}
emit "ACTIVE_CLOCK_REGIONS: total_design=$active_all / 20, u_dut=$active_dut / 20"

set dsp_cells [get_cells -quiet -hierarchical -filter {REF_NAME == DSP48E1 && NAME =~ "u_dut/u_v2_pe_array/*"}]
set dsp_gated 0
foreach d $dsp_cells {
    set cem_net [get_nets -quiet -of_objects [get_pins -quiet -of_objects $d -filter {REF_PIN_NAME == CEM}]]
    if {$cem_net ne "" && [string first "<const1>" $cem_net] < 0} {
        incr dsp_gated
    }
}
emit "PE_DSP_GATING: gated_cem=$dsp_gated / [llength $dsp_cells]"

if {$out_report ne ""} {
    set fh [open $out_report w]
    puts $fh [join $lines "\n"]
    close $fh
}
exit
