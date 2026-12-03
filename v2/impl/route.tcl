# Author: wolf111108
# EN: Implement the standalone matrix core on the VC709 and separate internal STA from interface timing.
# 中文：对 VC709 上的独立矩阵核心执行布局布线，分别报告内部和接口时序。
# Run via v2/scripts/run_route.sh. All generated files are relative to the run directory.

source [file join [file dirname [info script]] setup_endpoints.tcl]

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

# Same three route counters as dse/result_reader/implement.tcl (Vivado 2018.3).
proc route_count {report label} {
    set pattern [format {# of %s\.+\s*:\s*([0-9,]+)} $label]
    if {![regexp -nocase $pattern $report -> count]} {error "Missing route counter: $label"}
    return [string map {, ""} $count]
}

proc stage_reports {stage} {
    report_utilization -file ${stage}_util.rpt
    report_timing_summary -delay_type min_max -report_unconstrained -file ${stage}_timing.rpt
}

# Timing fixture ports are inside the routed design; include combinational
# ready/valid paths which cross from launch directly into a capture FF.
proc registered_path_reports {} {
    set regs [all_registers]
    set core [filter $regs {NAME =~ "u_dut/*"}]
    set launch [filter $regs {NAME =~ "launch_q*reg*"}]
    set capture [filter $regs {NAME =~ "capture_q*reg*"}]
    foreach {name cells} [list core $core launch $launch capture $capture] {
        if {![llength $cells]} {error "Missing $name registers in physical timing fixture"}
    }
    foreach {check delay} {setup max hold min} {
        foreach {group from to} [list internal $core $core input $launch $core \
                                     output $core $capture through $launch $capture] {
            if {![llength [get_timing_paths -quiet -delay_type $delay -max_paths 1 -from $from -to $to]]} {
                error "Missing $group $check paths in physical timing fixture"
            }
            report_timing -delay_type $delay -max_paths 20 -from $from -to $to -file routed_${check}_${group}.rpt
        }
    }
}

proc report_acc_placement {p c stage placement} {
    if {[catch {acc_column_placement::report $p $c $stage} message]} {
        if {$placement eq "columns"} {error $message}
        puts "WARNING: Could not report unconstrained ACC distances after $stage: $message"
    }
}

proc implement {v2 p c k period {top v2_gemm_core} {row_drain_lanes 0} {acc_placement default} {window_profile row}} {
    set part xc7vx690tffg1761-2
    if {$top ni {v2_gemm_core v2_resident_registered}} {error "Unsupported top: $top"}
    if {![string is integer -strict $row_drain_lanes] || $row_drain_lanes < 0} {
        error "Expected a nonnegative ROW_DRAIN_LANES"
    }
    if {$acc_placement ni {default columns soft16}} {
        error "Unknown ACC placement mode: $acc_placement"
    }
    if {$acc_placement eq "columns" && $row_drain_lanes != 32} {
        error "ACC column placement requires ROW_DRAIN_LANES=32"
    }
    set soft16 [expr {$acc_placement eq "soft16"}]
    if {$window_profile ni {row serial snapshot}} {error "Unknown IA/ACC profile: $window_profile"}
    set window_write [expr {$window_profile ne "row"}]
    if {$window_write && (!$soft16 || $row_drain_lanes != 64)} {
        error "Window replay requires the soft16 core with 64 drain lanes"
    }
    set soft16_shape [expr {($p == 10 && $c in {128 256}) || ($p == 8 && $c == 256)}]
    if {$soft16 && (!$soft16_shape || $k != 768 || $row_drain_lanes ni {32 64})} {
        error "soft16 supports 10x256, 10x128 and 8x256 with K_MAX=768 and 32 or 64 drain lanes"
    }
    set impl_scripts [list [file join $v2 impl route.tcl] [file join $v2 impl setup_endpoints.tcl]]
    if {$window_profile eq "snapshot"} {
        set snapshot_script [file join $v2 impl report_snapshot_paths.tcl]
        lappend impl_scripts $snapshot_script
        source $snapshot_script
    }
    if {$row_drain_lanes == 32 && !$soft16} {
        set adjacency_script [file join $v2 impl acc_column_placement.tcl]
        lappend impl_scripts $adjacency_script
        source $adjacency_script
    }
    set registered [expr {$top eq "v2_resident_registered"}]
    set period [format %.3f $period]
    # Constrain synthesis as well as implementation. Keep the resolved XDC
    # next to the reports so each measured clock / I/O budget is recoverable.
    if {$registered} {
        if {$period != 5.000} {error "The VC709 differential oscillator is fixed at 5.000 ns"}
        set xdc_file vc709_registered.xdc
        write_text $xdc_file [read_text [file join $v2 impl $xdc_file]]
    } else {
        set xdc_file core_ooc.xdc
        set constraints [string map [list @PERIOD_NS@ $period] [read_text [file join $v2 impl core_ooc.xdc.in]]]
        if {$window_write} {
            # Site of u_bufg in the VC709 soft16 registered timing report (a4d9244).
            append constraints "\n" {set_property HD.CLK_SRC BUFGCTRL_X0Y16 [get_ports clk]}
        }
        write_text $xdc_file $constraints
    }
    set_param general.maxThreads 4
    create_project -in_memory -part $part
    set files {}
    foreach line [split [read_text [file join $v2 rtl files.f]] "\n"] {
        set path [string trim $line]
        if {$path ne "" && ![string match "#*" $path]} {
            lappend files [file normalize [file join $v2 .. $path]]
        }
    }
    if {$registered} {lappend files [file join $v2 impl ${top}.sv]}
    add_files -norecurse $files
    foreach f [get_files -quiet *.v] {set_property file_type SystemVerilog $f}
    set defines {}
    if {$soft16} {
        set defines {V2_SOFT16_PLANE}
        if {$window_profile eq "snapshot"} {lappend defines V2_ACC_SNAPSHOT}
        if {!$registered && $row_drain_lanes == 64} {
            lappend defines V2_BARE_L64_WRITE_BUFFERS
        }
        set_property verilog_define $defines [current_fileset]
    }
    set_property top $top [current_fileset]
    add_files -fileset constrs_1 -norecurse [file normalize $xdc_file]
    set generics [list P=$p C=$c K_MAX=$k ROW_DRAIN_LANES=$row_drain_lanes]
    if {$soft16 && !$registered} {lappend generics RESIDENT_TILES=2}
    if {$window_write} {lappend generics IA_WINDOW_WRITE=1}
    set generic_args {}
    foreach generic $generics {lappend generic_args -generic $generic}
    set placement_info "acc_placement=$acc_placement"
    if {$acc_placement eq "columns"} {append placement_info "\nacc_stack_order=serpentine_after_quantiles"}
    write_text config.txt "tool=[version -short]\npart=$part\ntop=$top\ngenerics=$generics\nperiod_ns=$period\nthreads=4\n$placement_info\nwindow_profile=$window_profile\nverilog_defines=$defines\nimpl_scripts=$impl_scripts\nfiles=[join $files \n]"
    write_text stage.txt synth_design
    if {$registered} {
        synth_design -top $top {*}$generic_args
    } else {
        synth_design -top $top -mode out_of_context {*}$generic_args
    }
    report_utilization -hierarchical -file synth_hierarchy.rpt
    if {$window_write} {
        if {$registered} {
            set ia_bits [llength [get_pins -of_objects [get_cells u_dut] -filter {DIRECTION == IN && NAME =~ "u_dut/act_data*"}]]
        } else {
            set ia_bits [llength [get_ports -filter {DIRECTION == IN && NAME =~ "act_data*"}]]
        }
        if {$ia_bits != 16 * 8 * $p} {error "Expected a full IA window at the core boundary, found $ia_bits bits"}
    }
    if {[llength [get_clocks -quiet core_clk]] != 1 ||
        abs([get_property PERIOD [get_clocks core_clk]] - $period) > 0.001} {
        error "Missing or mismatched core_clk constraint"
    }
    set dsp_count [llength [get_cells -quiet -hierarchical -filter {REF_NAME == DSP48E1}]]
    # Two rows share one multiply DSP per complete three-column group or
    # two-column remainder. Each output has its own dedicated ACC DSP.
    set pe_dsps [expr {$p * $c + ($p / 2) * (($c + 1) / 3)}]
    if {$soft16} {
        set multiply_dsps [expr {($p / 2) * (($c + 1) / 3)}]
        if {$dsp_count != $multiply_dsps} {error "Expected $multiply_dsps packed multiply DSPs only, found $dsp_count"}
        set brams36 [llength [get_cells -quiet -hierarchical -filter {REF_NAME == RAMB36E1}]]
        set brams18 [llength [get_cells -quiet -hierarchical -filter {REF_NAME == RAMB18E1}]]
        # Two halves, each with 16,384 IA rows of P bytes and 4,096 W4 rows.
        set payload_bits [expr {2 * (16384 * 8 * $p + 4096 * 4 * $c)}]
        if {36864*$brams36 + 18432*$brams18 < $payload_bits} {
            error "Insufficient inferred BRAM payload for soft16 ping/pong stores"
        }
        set pe_dsps $multiply_dsps
    }
    if {$dsp_count < $pe_dsps} {
        error "Expected at least $pe_dsps PE DSP48E1, saw $dsp_count in synthesis"
    }
    write_text stage.txt opt_design
    opt_design
    stage_reports opt
    if {$acc_placement eq "columns"} {
        write_text stage.txt apply_acc_column_placement
        acc_column_placement::apply $p $c
    }
    write_text stage.txt place_design
    place_design
    stage_reports placed
    if {$row_drain_lanes == 32 && !$soft16} {
        report_acc_placement $p $c placed $acc_placement
    }
    report_design_analysis -congestion -file placed_congestion.rpt
    write_text stage.txt phys_opt_design
    phys_opt_design
    stage_reports physopt
    if {$row_drain_lanes == 32 && !$soft16} {
        report_acc_placement $p $c physopt $acc_placement
        if {[catch {acc_column_placement::report_shift_controls $p $c} message]} {
            puts "WARNING: Could not report post-physopt ACC shift sources: $message"
        }
    }
    if {$acc_placement eq "columns" || $window_write} {
        # Preserve the actual placement for inspection or a route retry after congestion.
        write_checkpoint -force ${top}_physopt.dcp
    }
    write_text stage.txt route_design
    set failed [catch {route_design} message]
    report_route_status -file route_status.rpt
    if {$failed} {
        if {$row_drain_lanes == 32 && !$soft16} {
            puts stderr "Check placed_congestion.rpt, physopt_timing.rpt and acc_adjacency_physopt_summary.csv."
        }
        error $message
    }
    set route_report [read_text route_status.rpt]
    set total [route_count $route_report "routable nets"]
    set full [route_count $route_report "fully routed nets"]
    set errors [route_count $route_report "nets with routing errors"]
    if {$total <= 0 || $full != $total || $errors != 0} {
        error "Incomplete route: routable=$total fully_routed=$full errors=$errors (route_status.rpt)"
    }

    write_text stage.txt routed_reports
    stage_reports routed
    report_utilization -hierarchical -file routed_hierarchy.rpt
    report_drc -file routed_drc.rpt
    report_high_fanout_nets -max_nets 30 -file routed_fanout.rpt
    if {$registered} {
        registered_path_reports
    } else {
        set regs [all_registers]
        set inputs [get_ports -filter {DIRECTION == IN && NAME != clk}]
        foreach {check delay} {setup max hold min} {
            report_timing -delay_type $delay -max_paths 20 -from $regs -to $regs -file routed_${check}_internal.rpt
            report_timing -delay_type $delay -max_paths 20 -from $inputs -to $regs -file routed_${check}_input.rpt
            report_timing -delay_type $delay -max_paths 20 -from $regs -to [all_outputs] -file routed_${check}_output.rpt
        }
    }
    write_checkpoint -force ${top}_routed.dcp
    lassign [slack_summary [read_text routed_timing.rpt]] wns tns sf whs ths hf wpws pf
    write_text summary.csv "p,c,k_max,period_ns,dsp48e1_synth,full_nets,route_errors,wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing\n$p,$c,$k,$period,$dsp_count,$full,$errors,$wns,$tns,$sf,$whs,$ths,$hf,$wpws,$pf"
    report_setup_endpoints routed_setup_endpoints.tsv $sf
    if {$window_profile eq "snapshot"} {report_snapshot_paths}
    if {$sf || $hf || $pf} {
        write_text stage.txt routed_timing_failed
        error "Routed, timing missed: WNS=$wns WHS=$whs WPWS=$wpws ns (summary.csv)"
    }
    write_text stage.txt complete
}

# Report an existing checkpoint without re-running implementation.
if {[lindex $argv 0] eq "--setup-endpoints"} {
    if {[llength $argv] != 3} {error "Expected: --setup-endpoints routed.dcp output.tsv"}
    open_checkpoint [lindex $argv 1]
    set summary [report_timing_summary -delay_type min_max -return_string]
    report_setup_endpoints [lindex $argv 2] [lindex [slack_summary $summary] 2]
    exit 0
}

set v2 [file normalize [file join [file dirname [info script]] ..]]
if {[llength $argv] ni {4 5 6 7 8} || [catch {implement $v2 {*}$argv} message]} {
    if {![info exists message]} {set message "Expected: P C K_MAX period_ns ?top? ?row_drain_lanes? ?default|columns|soft16? ?row|serial|snapshot?"}
    puts stderr $message
    exit 1
}
exit 0
