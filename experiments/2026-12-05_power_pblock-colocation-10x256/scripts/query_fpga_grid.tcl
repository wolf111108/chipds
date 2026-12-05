# Author: wolf111108
# EN: Query xc7vx690t clock-region physical coordinates, per-module resource counts,
#     and Manhattan wire spans on a routed 10x256 checkpoint.
# 中文：查询 xc7vx690t 时钟区物理坐标范围、子模块资源计数及已布线 DCP 的关键单元曼哈顿跨度。

set dcp [lindex $argv 0]
set out_report [lindex $argv 1]
open_checkpoint $dcp

set lines {}
proc emit {s} {
    upvar 1 lines lines
    puts $s
    lappend lines $s
}

proc site_bbox {sites prefix} {
    if {![llength $sites]} { return "NONE(0)" }
    set xs {}; set ys {}
    foreach s $sites {
        if {[regexp "${prefix}_X(\[0-9\]+)Y(\[0-9\]+)" $s -> x y]} {
            lappend xs $x
            lappend ys $y
        }
    }
    set xs [lsort -integer $xs]
    set ys [lsort -integer $ys]
    return [format "%s_X%dY%d:%s_X%dY%d(%d)" $prefix [lindex $xs 0] [lindex $ys 0] $prefix [lindex $xs end] [lindex $ys end] [llength $sites]]
}

emit "=== 1. XC7VX690T CLOCK REGION PHYSICAL GRID ==="
foreach cr [lsort -dictionary [get_clock_regions]] {
    set sl [get_sites -quiet -of_objects $cr -filter {SITE_TYPE =~ "SLICE*"}]
    set ds [get_sites -quiet -of_objects $cr -filter {SITE_TYPE == "DSP48E1"}]
    set b36 [get_sites -quiet -of_objects $cr -filter {SITE_TYPE == "RAMBFIFO36E1"}]
    set b18 [get_sites -quiet -of_objects $cr -filter {SITE_TYPE == "RAMB18E1"}]
    emit [format "%-6s | %-34s | %-28s | %-32s | RAMB18=%d" \
        $cr [site_bbox $sl SLICE] [site_bbox $ds DSP48] [site_bbox $b36 RAMB36] [llength $b18]]
}

set sysclk_site [get_property SITE [get_ports -quiet sys_clk_p]]
set bufg_site   [get_property SITE [get_cells -quiet u_bufg]]
emit "CLOCK_SITES: sys_clk_p=$sysclk_site u_bufg=$bufg_site"

emit "\n=== 2. CURRENT CLOCK REGION SPREAD (ALL LEAF CELLS vs U_DUT) ==="
array set all_cnt {}; array set dut_lut {}; array set dut_ff {}; array set dut_dsp {}; array set dut_r36 {}; array set dut_r18 {}
foreach cr [get_clock_regions] {
    set all_cnt($cr) 0; set dut_lut($cr) 0; set dut_ff($cr) 0; set dut_dsp($cr) 0; set dut_r36($cr) 0; set dut_r18($cr) 0
}
foreach cell [get_cells -hierarchical -filter {PRIMITIVE_LEVEL == LEAF}] {
    set site [get_property -quiet SITE $cell]
    if {$site eq ""} continue
    set cr [get_property -quiet CLOCK_REGION [get_sites -quiet $site]]
    if {$cr eq ""} continue
    incr all_cnt($cr)
    set name [get_property NAME $cell]
    if {![string match "u_dut/*" $name]} continue
    set ref [get_property REF_NAME $cell]
    if {[string match "LUT*" $ref] || [string match "RAMD*" $ref] || [string match "RAMS*" $ref] || [string match "SRL*" $ref]} {
        incr dut_lut($cr)
    } elseif {[string match "FD*" $ref]} {
        incr dut_ff($cr)
    } elseif {$ref eq "DSP48E1"} {
        incr dut_dsp($cr)
    } elseif {$ref eq "RAMB36E1"} {
        incr dut_r36($cr)
    } elseif {$ref eq "RAMB18E1"} {
        incr dut_r18($cr)
    }
}
set active_all 0; set active_dut 0
foreach cr [lsort -dictionary [get_clock_regions]] {
    if {$all_cnt($cr) > 0} { incr active_all }
    set dsum [expr {$dut_lut($cr)+$dut_ff($cr)+$dut_dsp($cr)+$dut_r36($cr)+$dut_r18($cr)}]
    if {$dsum > 0} { incr active_dut }
    if {$all_cnt($cr) > 0} {
        emit [format "CR %-6s : ALL_LEAF=%6d | u_dut LUT=%5d FF=%6d DSP=%3d RAMB36=%3d RAMB18=%2d" \
            $cr $all_cnt($cr) $dut_lut($cr) $dut_ff($cr) $dut_dsp($cr) $dut_r36($cr) $dut_r18($cr)]
    }
}
emit "ACTIVE_CLOCK_REGIONS: total_design=$active_all / 20, u_dut=$active_dut / 20"

proc dist_stats {dists label} {
    upvar 1 lines lines
    if {![llength $dists]} { emit "$label : N=0"; return }
    set s [lsort -integer $dists]
    set n [llength $s]
    set sum 0
    foreach d $s { incr sum $d }
    set p50 [lindex $s [expr {$n / 2}]]
    set p90 [lindex $s [expr {($n * 9) / 10}]]
    set p99 [lindex $s [expr {($n * 99) / 100}]]
    emit [format "%-42s : N=%4d min=%3d p50=%3d p90=%3d p99=%3d max=%3d mean=%.2f" \
        $label $n [lindex $s 0] $p50 $p90 $p99 [lindex $s end] [expr {1.0*$sum/$n}]]
}

emit "\n=== 3. MANHATTAN SLICE / CLOCK-REGION SPANS OF HIGH-ACTIVITY DATA PATHS ==="
set ab_dists {}
for {set p 0} {$p < 5} {incr p} {
    for {set col 0} {$col < 256} {incr col} {
        set pack_base [expr {($col / 3) * 3}]
        set off [expr {$col - $pack_base}]
        for {set r 0} {$r < 2} {incr r} {
            set a [get_cells -quiet "u_dut/u_v2_pe_array/g_pair\[$p\].g_pack\[$pack_base\].u_cluster/g_row_acc\[$r\].g_col_acc\[$off\].u_acc/partial_q_reg\[0\]"]
            set b [get_cells -quiet "u_dut/u_v2_pe_array/g_pair\[$p\].g_pack\[$pack_base\].g_row_wire\[$r\].g_col_wire\[$off\].drain_q_reg\[0\]"]
            if {[llength $a] == 1 && [llength $b] == 1} {
                set sa [get_property SITE $a]; set sb [get_property SITE $b]
                if {[regexp {SLICE_X([0-9]+)Y([0-9]+)} $sa -> ax ay] && [regexp {SLICE_X([0-9]+)Y([0-9]+)} $sb -> bx by]} {
                    lappend ab_dists [expr {abs($ax-$bx) + abs($ay-$by)}]
                }
            }
        }
    }
}
dist_stats $ab_dists {PE ACC_A(partial_q[0])->ACC_B(drain_q[0])}

set drain_deq_dists {}
for {set l 0} {$l < 64} {incr l} {
    set sreg [get_cells -quiet "u_dut/g_row_drain.u_row_drain/g_lane\[$l\].sum_q_reg\[10\]"]
    set dreg [get_cells -quiet "u_dut/g_row_drain.u_row_drain/g_lane\[$l\].u_dequant/acc_q_reg\[2\]\[10\]_srl3"]
    if {[llength $sreg] == 1 && [llength $dreg] == 1} {
        set sa [get_property SITE $sreg]; set sb [get_property SITE $dreg]
        if {[regexp {SLICE_X([0-9]+)Y([0-9]+)} $sa -> ax ay] && [regexp {SLICE_X([0-9]+)Y([0-9]+)} $sb -> bx by]} {
            lappend drain_deq_dists [expr {abs($ax-$bx) + abs($ay-$by)}]
        }
    }
}
dist_stats $drain_deq_dists {Drain sum_q[0] -> u_dequant (Slice dist)}

set w_cr_hops {}
for {set g 0} {$g < 8} {incr g} {
    set ramb [get_cells -quiet "u_dut/u_mm_tile_frontend/g_w_pipeline.g_weight_group\[$g\].u_mm_tile_ram_weight/memory_reg_0"]
    if {[llength $ramb] != 1} continue
    set cr_w [get_property CLOCK_REGION [get_sites [get_property SITE $ramb]]]
    regexp {X([0-9]+)Y([0-9]+)} $cr_w -> wx wy
    for {set p 0} {$p < 5} {incr p} {
        set col_mid [expr {(($g * 32 + 15) / 3) * 3}]
        set pe [get_cells -quiet "u_dut/u_v2_pe_array/g_pair\[$p\].g_pack\[$col_mid\].u_cluster/g_row_acc\[0\].g_col_acc\[0\].u_acc/partial_q_reg\[0\]"]
        if {[llength $pe] != 1} continue
        set cr_p [get_property CLOCK_REGION [get_sites [get_property SITE $pe]]]
        regexp {X([0-9]+)Y([0-9]+)} $cr_p -> px py
        lappend w_cr_hops [expr {abs($wx-$px) + abs($wy-$py)}]
    }
}
dist_stats $w_cr_hops {Weight_BRAM[g] -> PE_Cluster[g] (CR hops)}

if {$out_report ne ""} {
    set fh [open $out_report w]
    puts $fh [join $lines "\n"]
    close $fh
}
exit
