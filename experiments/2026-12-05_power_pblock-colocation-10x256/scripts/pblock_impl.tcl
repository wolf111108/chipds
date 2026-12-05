# Author: wolf111108
# EN: Controlled two-stage Vivado implementation for Pblock co-location ablation on 10x256 snapshot.
#     Stage 1 (synth_opt): Run synthesis + opt_design once and save a common logical netlist DCP.
#     Stage 2 (place_route): Open common opt DCP, apply arm-specific Pblocks (+ optional power_opt_design),
#                            run place_design -> phys_opt_design -> route_design, and emit full STA/util reports.
# 中文：10x256 快照版 Pblock 布局共置对照实验的两阶段受控实现脚本（同源 opt.dcp 分叉布局布线）。

set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize [file join $script_dir .. .. ..]]
set v2_impl    [file join $repo_root v2 impl]

source [file join $v2_impl setup_endpoints.tcl]
source [file join $v2_impl report_snapshot_paths.tcl]

proc read_text {path} {
    set fh [open $path r]
    set data [read $fh]
    close $fh
    return $data
}

proc write_text {path data} {
    set fh [open $path w]
    puts $fh $data
    close $fh
}

proc route_count {report label} {
    set pattern [format {# of %s\.+\s*:\s*([0-9,]+)} $label]
    if {![regexp -nocase $pattern $report -> count]} {error "Missing route counter: $label"}
    return [string map {, ""} $count]
}

proc stage_reports {stage} {
    report_utilization -file ${stage}_util.rpt
    report_timing_summary -delay_type min_max -report_unconstrained -file ${stage}_timing.rpt
}

proc registered_path_reports {} {
    set regs [all_registers]
    set core [filter $regs {NAME =~ "u_dut/*"}]
    set launch [filter $regs {NAME =~ "launch_q*reg*"}]
    set capture [filter $regs {NAME =~ "capture_q*reg*"}]
    foreach {check delay} {setup max hold min} {
        foreach {group from to} [list internal $core $core input $launch $core \
                                     output $core $capture through $launch $capture] {
            report_timing -delay_type $delay -max_paths 20 -from $from -to $to -file routed_${check}_${group}.rpt
        }
    }
}

proc apply_arm_pblocks {arm_name} {
    set core_cells {}
    for {set g 0} {$g < 8} {incr g} {
        set grp_cells($g) {}
        set grp_dsp($g) 0
        set grp_r36($g) 0
    }
    set placeable [get_cells -hierarchical -filter {IS_PRIMITIVE == 1 && PRIMITIVE_LEVEL != INTERNAL}]
    foreach cell $placeable {
        set name [get_property NAME $cell]
        if {![string match "u_dut/*" $name] && ![string match "launch_q*" $name] && ![string match "capture_q*" $name]} {
            continue
        }
        set ref [get_property REF_NAME $cell]
        set g -1
        if {[regexp {^u_dut/u_mm_tile_frontend/.*g_weight_group\[([0-9]+)\]} $name -> wg]} {
            set g $wg
        } elseif {[regexp {^u_dut/u_v2_pe_array/g_pair\[[0-9]+\]\.g_pack\[([0-9]+)\]} $name -> cb]} {
            set g [expr {$cb / 32}]
            if {$g > 7} { set g 7 }
        } elseif {[regexp {^u_dut/u_v2_pe_array/g_vector_shift\.g_col\[([0-9]+)\]} $name -> col]} {
            set g [expr {$col / 32}]
            if {$g > 7} { set g 7 }
        } elseif {[regexp {^u_dut/u_v2_pe_array/.*g_lane\[([0-9]+)\]} $name -> pl]} {
            set g [expr {$pl / 8}]
            if {$g > 7} { set g 7 }
        } elseif {[regexp {^u_dut/g_row_drain\.u_row_drain/.*g_lane\[([0-9]+)\]} $name -> dl]} {
            set g [expr {$dl / 8}]
            if {$g > 7} { set g 7 }
        }
        if {$g >= 0} {
            lappend grp_cells($g) $cell
            if {$ref eq "DSP48E1"} { incr grp_dsp($g) }
            if {$ref eq "RAMB36E1"} { incr grp_r36($g) }
        } else {
            lappend core_cells $cell
        }
    }

    set audit_lines [list "arm=$arm_name" "shared_core_cells=[llength $core_cells]"]
    set total_grp_dsp 0
    set total_grp_r36 0
    for {set g 0} {$g < 8} {incr g} {
        incr total_grp_dsp $grp_dsp($g)
        incr total_grp_r36 $grp_r36($g)
        lappend audit_lines [format "group_%d: cells=%6d dsp=%2d ramb36=%2d" $g [llength $grp_cells($g)] $grp_dsp($g) $grp_r36($g)]
        if {$grp_r36($g) != 32} {
            error "Expected 32 weight RAMB36E1 in group $g, got $grp_r36($g)"
        }
    }
    if {$total_grp_dsp != 425} {
        error "Expected 425 PE DSP48E1 across 8 groups, got $total_grp_dsp"
    }

    if {$arm_name in {arm1_pblock_8grp_cr arm3_pblock_8grp_cr_pwropt}} {
        create_pblock pblock_core
        resize_pblock pblock_core -add {CLOCKREGION_X0Y2:CLOCKREGION_X1Y5}
        add_cells_to_pblock pblock_core $core_cells

        set cr_map {
            0 CLOCKREGION_X0Y2
            1 CLOCKREGION_X0Y3
            2 CLOCKREGION_X0Y4
            3 CLOCKREGION_X0Y5
            4 CLOCKREGION_X1Y5
            5 CLOCKREGION_X1Y4
            6 CLOCKREGION_X1Y3
            7 CLOCKREGION_X1Y2
        }
        dict for {g cr} $cr_map {
            create_pblock pblock_grp_$g
            resize_pblock pblock_grp_$g -add $cr
            add_cells_to_pblock pblock_grp_$g $grp_cells($g)
            lappend audit_lines "pblock_grp_$g -> $cr"
        }
    } elseif {$arm_name in {arm2_pblock_6cr_compact arm4_pblock_6cr_compact_pwropt}} {
        create_pblock pblock_core
        resize_pblock pblock_core -add {CLOCKREGION_X0Y2:CLOCKREGION_X1Y4}
        add_cells_to_pblock pblock_core $core_cells

        set west_cells {}
        set east_cells {}
        for {set g 0} {$g < 4} {incr g} { lappend west_cells {*}$grp_cells($g) }
        for {set g 4} {$g < 8} {incr g} { lappend east_cells {*}$grp_cells($g) }

        create_pblock pblock_west
        resize_pblock pblock_west -add {CLOCKREGION_X0Y2:CLOCKREGION_X0Y4}
        add_cells_to_pblock pblock_west $west_cells

        create_pblock pblock_east
        resize_pblock pblock_east -add {CLOCKREGION_X1Y2:CLOCKREGION_X1Y4}
        add_cells_to_pblock pblock_east $east_cells

        lappend audit_lines "pblock_core -> CLOCKREGION_X0Y2:CLOCKREGION_X1Y4"
        lappend audit_lines "pblock_west (g=0..3) -> CLOCKREGION_X0Y2:CLOCKREGION_X0Y4 ([llength $west_cells] cells)"
        lappend audit_lines "pblock_east (g=4..7) -> CLOCKREGION_X1Y2:CLOCKREGION_X1Y4 ([llength $east_cells] cells)"
    } else {
        error "Unknown arm_name: $arm_name"
    }

    write_text pblock_binding_audit.txt [join $audit_lines "\n"]
}

set mode [lindex $argv 0]
set_param general.maxThreads 4

if {$mode eq "synth_opt"} {
    set out_dir [file normalize [lindex $argv 1]]
    file mkdir $out_dir
    cd $out_dir

    set part xc7vx690tffg1761-2
    set top  v2_resident_registered
    set p 10; set c 256; set k 768; set lanes 64; set period 5.000

    write_text vc709_registered.xdc [read_text [file join $v2_impl vc709_registered.xdc]]
    create_project -in_memory -part $part

    set files {}
    foreach line [split [read_text [file join $repo_root v2 rtl files.f]] "\n"] {
        set path [string trim $line]
        if {$path ne "" && ![string match "#*" $path]} {
            lappend files [file normalize [file join $repo_root $path]]
        }
    }
    lappend files [file join $v2_impl ${top}.sv]
    add_files -norecurse $files
    foreach f [get_files -quiet *.v] {set_property file_type SystemVerilog $f}

    set defines {V2_SOFT16_PLANE V2_ACC_SNAPSHOT}
    set_property verilog_define $defines [current_fileset]
    set_property top $top [current_fileset]
    add_files -fileset constrs_1 -norecurse [file normalize vc709_registered.xdc]

    write_text stage.txt synth_design
    synth_design -top $top -generic P=$p -generic C=$c -generic K_MAX=$k -generic ROW_DRAIN_LANES=$lanes -generic IA_WINDOW_WRITE=1
    report_utilization -hierarchical -file synth_hierarchy.rpt

    write_text stage.txt opt_design
    opt_design
    stage_reports opt
    write_checkpoint -force ${top}_opt.dcp
    write_text stage.txt opt_complete
    exit 0
} elseif {$mode eq "place_route"} {
    set arm_name [lindex $argv 1]
    set opt_dcp  [file normalize [lindex $argv 2]]
    set out_dir  [file normalize [lindex $argv 3]]
    file mkdir $out_dir
    cd $out_dir

    set top v2_resident_registered
    set p 10; set c 256; set k 768; set period 5.000

    write_text stage.txt open_opt_dcp
    open_checkpoint $opt_dcp

    write_text stage.txt apply_pblocks
    apply_arm_pblocks $arm_name

    if {$arm_name in {arm3_pblock_8grp_cr_pwropt arm4_pblock_6cr_compact_pwropt}} {
        write_text stage.txt power_opt_design
        power_opt_design
        report_power_opt -file pwropt.rpt
    }

    write_text stage.txt place_design
    place_design
    stage_reports placed
    report_design_analysis -congestion -file placed_congestion.rpt

    write_text stage.txt phys_opt_design
    phys_opt_design
    stage_reports physopt
    write_checkpoint -force ${top}_physopt.dcp

    write_text stage.txt route_design
    set failed [catch {route_design} message]
    report_route_status -file route_status.rpt
    if {$failed} {
        write_text stage.txt route_failed
        error $message
    }

    set route_report [read_text route_status.rpt]
    set total  [route_count $route_report "routable nets"]
    set full   [route_count $route_report "fully routed nets"]
    set errors [route_count $route_report "nets with routing errors"]
    if {$total <= 0 || $full != $total || $errors != 0} {
        write_text stage.txt route_incomplete
        error "Incomplete route: routable=$total fully_routed=$full errors=$errors"
    }

    write_text stage.txt routed_reports
    stage_reports routed
    report_utilization -hierarchical -file routed_hierarchy.rpt
    report_drc -file routed_drc.rpt
    report_high_fanout_nets -max_nets 30 -file routed_fanout.rpt
    registered_path_reports
    write_checkpoint -force ${top}_routed.dcp

    set dsp_count [llength [get_cells -quiet -hierarchical -filter {REF_NAME == DSP48E1}]]
    lassign [slack_summary [read_text routed_timing.rpt]] wns tns sf whs ths hf wpws pf
    write_text summary.csv "arm,p,c,k_max,period_ns,dsp48e1,full_nets,route_errors,wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing\n$arm_name,$p,$c,$k,$period,$dsp_count,$full,$errors,$wns,$tns,$sf,$whs,$ths,$hf,$wpws,$pf"
    report_setup_endpoints routed_setup_endpoints.tsv $sf
    report_snapshot_paths

    if {$sf || $hf || $pf} {
        write_text stage.txt routed_timing_failed
    } else {
        write_text stage.txt complete
    }
    exit 0
} else {
    error "Usage: vivado -mode batch -source pblock_impl.tcl -tclargs [synth_opt <out_dir> | place_route <arm_name> <opt_dcp> <out_dir>]"
}
