# Author: wolf111108
# EN: Implement the standalone matrix core on the VC709 and separate internal STA from interface timing.
# 中文：对 VC709 上的独立矩阵核心执行布局布线，分别报告内部和接口时序。
# Run via v2/scripts/run_route.sh. All generated files are relative to the run directory.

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

proc slack_summary {timing_report} {
    # Global design summary covers setup, hold and pulse width. Save the negative
    # slack totals as well so that failing runs can be compared at fixed scale.
    set found_header 0
    foreach line [split $timing_report "\n"] {
        if {[string match "*WNS(ns)*WHS(ns)*WPWS(ns)*" $line]} {
            set found_header 1
        } elseif {$found_header && [scan $line "%f %f %d %d %f %f %d %d %f %f %d %d" \
                    wns tns sf st whs ths hf ht wpws tpws pf pt] == 12} {
            if {$st == 0 || $ht == 0} {error "No setup or hold endpoints in timing summary"}
            return [list $wns $tns $sf $whs $ths $hf $wpws $pf]
        }
    }
    error "Missing design timing summary in routed_timing.rpt"
}

proc stage_reports {stage} {
    report_utilization -file ${stage}_util.rpt
    report_timing_summary -delay_type min_max -report_unconstrained -file ${stage}_timing.rpt
}

proc implement {v2 p c k period} {
    set part xc7vx690tffg1761-2
    set top v2_gemm_core
    set period [format %.3f $period]
    # Constrain synthesis as well as implementation. Keep the resolved XDC
    # next to the reports so each measured clock / I/O budget is recoverable.
    set xdc [string map [list @PERIOD_NS@ $period] [read_text [file join $v2 impl core_ooc.xdc.in]]]
    write_text core_ooc.xdc $xdc
    set_param general.maxThreads 4
    create_project -in_memory -part $part
    set files {}
    foreach line [split [read_text [file join $v2 rtl files.f]] "\n"] {
        set path [string trim $line]
        if {$path ne "" && ![string match "#*" $path]} {
            lappend files [file normalize [file join $v2 .. $path]]
        }
    }
    add_files -norecurse $files
    foreach f [get_files -quiet *.v] {set_property file_type SystemVerilog $f}
    set_property top $top [current_fileset]
    add_files -fileset constrs_1 -norecurse [file normalize core_ooc.xdc]
    set generics [list P=$p C=$c K_MAX=$k]
    write_text config.txt "tool=[version -short]\npart=$part\ntop=$top\ngenerics=$generics\nperiod_ns=$period\nthreads=4\nfiles=[join $files \n]"
    write_text stage.txt synth_design
    synth_design -top $top -mode out_of_context -generic P=$p -generic C=$c -generic K_MAX=$k
    if {[llength [get_clocks -quiet core_clk]] != 1 ||
        abs([get_property PERIOD [get_clocks core_clk]] - $period) > 0.001} {
        error "Missing or mismatched core_clk constraint"
    }
    set dsp_count [llength [get_cells -quiet -hierarchical -filter {REF_NAME == DSP48E1}]]
    # Two rows share one multiply DSP per complete three-column group or
    # two-column remainder. Each output has its own dedicated ACC DSP.
    set pe_dsps [expr {$p * $c + ($p / 2) * (($c + 1) / 3)}]
    if {$dsp_count < $pe_dsps} {
        error "Expected at least $pe_dsps PE DSP48E1, saw $dsp_count in synthesis"
    }
    write_text stage.txt opt_design
    opt_design
    stage_reports opt
    write_text stage.txt place_design
    place_design
    stage_reports placed
    report_design_analysis -congestion -file placed_congestion.rpt
    write_text stage.txt phys_opt_design
    phys_opt_design
    stage_reports physopt
    write_text stage.txt route_design
    set failed [catch {route_design} message]
    report_route_status -file route_status.rpt
    if {$failed} {error $message}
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
    set regs [all_registers]
    set inputs [get_ports -filter {DIRECTION == IN && NAME != clk}]
    foreach {check delay} {setup max hold min} {
        report_timing -delay_type $delay -max_paths 20 -from $regs -to $regs -file routed_${check}_internal.rpt
        report_timing -delay_type $delay -max_paths 20 -from $inputs -to $regs -file routed_${check}_input.rpt
        report_timing -delay_type $delay -max_paths 20 -from $regs -to [all_outputs] -file routed_${check}_output.rpt
    }
    write_checkpoint -force v2_gemm_core_routed.dcp
    lassign [slack_summary [read_text routed_timing.rpt]] wns tns sf whs ths hf wpws pf
    write_text summary.csv "p,c,k_max,period_ns,dsp48e1_synth,full_nets,route_errors,wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing\n$p,$c,$k,$period,$dsp_count,$full,$errors,$wns,$tns,$sf,$whs,$ths,$hf,$wpws,$pf"
    if {$sf || $hf || $pf} {error "Routed, timing missed: WNS=$wns WHS=$whs WPWS=$wpws ns (summary.csv)"}
    write_text stage.txt complete
}

set v2 [file normalize [file join [file dirname [info script]] ..]]
if {[llength $argv] != 4 || [catch {implement $v2 {*}$argv} message]} {
    if {![info exists message]} {set message "Expected: P C K_MAX period_ns"}
    puts stderr $message
    exit 1
}
exit 0
