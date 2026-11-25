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

# Count primitive cells rather than inferring utilization from logical bytes.
proc report_buffer_bram {stage shared_words} {
    set csv "scope,ramb36e1,ramb18e1,bram36_equivalent"
    foreach {scope subfilter} {top {} shared_loader { && NAME =~ "*u_shared_loader*"}} {
        set n36 [llength [get_cells -quiet -hierarchical -filter "REF_NAME == RAMB36E1${subfilter}"]]
        set n18 [llength [get_cells -quiet -hierarchical -filter "REF_NAME == RAMB18E1${subfilter}"]]
        set bits($scope) [expr {$n36 * 36864 + $n18 * 18432}]
        append csv "\n$scope,$n36,$n18,[expr {$n36 + $n18 / 2.0}]"
    }
    write_text ${stage}_bram.csv $csv
    set payload_bits [expr {$shared_words * 128}]
    if {$bits(top) < $payload_bits} {
        error "BRAM primitives in the full design cannot hold the shared buffer ($payload_bits bits). See ${stage}_bram.csv."
    }
    if {$bits(shared_loader) < $payload_bits} {
        # Rebuilt hierarchy can rename RAMs. The total is a necessary condition,
        # but does not attribute enough physical BRAM to the shared store.
        puts "WARNING: BRAM primitives named under u_shared_loader account for $bits(shared_loader) of $payload_bits required bits. Inspect hierarchical utilization for shared-memory inference."
    }
}

proc report_acc_placement {p c stage placement} {
    if {[catch {acc_column_placement::report $p $c $stage} message]} {
        if {$placement eq "columns"} {error $message}
        puts "WARNING: Could not report unconstrained ACC distances after $stage: $message"
    }
}

proc implement {v2 p c k period {top v2_gemm_core} {row_drain_lanes 0} {acc_placement default}} {
    set part xc7vx690tffg1761-2
    if {$top ni {v2_gemm_core v2_buffered_gemm v2_buffered_registered v2_resident_registered}} {error "Unsupported top: $top"}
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
    if {$soft16 && ($p != 8 || $c != 256 || $k != 768 || $row_drain_lanes != 32 || $top ne "v2_resident_registered")} {
        error "soft16 requires the registered P8/C256/K768/L32 profile"
    }
    set impl_scripts [list [file join $v2 impl route.tcl] [file join $v2 impl setup_endpoints.tcl]]
    if {$row_drain_lanes == 32 && !$soft16} {
        set adjacency_script [file join $v2 impl acc_column_placement.tcl]
        lappend impl_scripts $adjacency_script
        source $adjacency_script
    }
    set registered [expr {$top in {v2_buffered_registered v2_resident_registered}}]
    set buffered [expr {$top in {v2_buffered_gemm v2_buffered_registered}}]
    set period [format %.3f $period]
    # Constrain synthesis as well as implementation. Keep the resolved XDC
    # next to the reports so each measured clock / I/O budget is recoverable.
    if {$registered} {
        if {$period != 5.000} {error "The VC709 differential oscillator is fixed at 5.000 ns"}
        set xdc_file vc709_registered.xdc
        write_text $xdc_file [read_text [file join $v2 impl $xdc_file]]
    } else {
        set xdc_file core_ooc.xdc
        write_text $xdc_file [string map [list @PERIOD_NS@ $period] [read_text [file join $v2 impl core_ooc.xdc.in]]]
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
    if {$soft16} {set_property verilog_define {V2_SOFT16_PLANE} [current_fileset]}
    set_property top $top [current_fileset]
    add_files -fileset constrs_1 -norecurse [file normalize $xdc_file]
    set generics [list P=$p C=$c K_MAX=$k ROW_DRAIN_LANES=$row_drain_lanes]
    if {$buffered} {
        set shared_words 183552
        lappend generics SHARED_WORDS=$shared_words
    }
    set generic_args {}
    foreach generic $generics {lappend generic_args -generic $generic}
    set placement_info "acc_placement=$acc_placement"
    if {$acc_placement eq "columns"} {append placement_info "\nacc_stack_order=serpentine_after_quantiles"}
    write_text config.txt "tool=[version -short]\npart=$part\ntop=$top\ngenerics=$generics\nperiod_ns=$period\nthreads=4\n$placement_info\nimpl_scripts=$impl_scripts\nfiles=[join $files \n]"
    write_text stage.txt synth_design
    if {$registered} {
        synth_design -top $top {*}$generic_args
    } else {
        synth_design -top $top -mode out_of_context {*}$generic_args
    }
    report_utilization -hierarchical -file synth_hierarchy.rpt
    if {$buffered} {report_buffer_bram synth $shared_words}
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
        if {36864*$brams36 + 18432*$brams18 < 8*(1048576+262144)} {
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
    if {$acc_placement eq "columns"} {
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
    if {$buffered} {report_buffer_bram routed $shared_words}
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
if {[llength $argv] ni {4 5 6 7} || [catch {implement $v2 {*}$argv} message]} {
    if {![info exists message]} {set message "Expected: P C K_MAX period_ns ?top? ?row_drain_lanes? ?default|columns?"}
    puts stderr $message
    exit 1
}
exit 0
