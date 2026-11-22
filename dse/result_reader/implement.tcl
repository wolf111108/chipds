# One Vivado process per point; invoked by run.py with the point as cwd.
proc save_text {path data} {
    set fp [open $path w]
    puts $fp $data
    close $fp
}

proc stage_reports {stage} {
    report_utilization -file ${stage}_util.rpt
    report_utilization -hierarchical -file ${stage}_hier.rpt
    report_timing_summary -delay_type min_max -report_unconstrained -file ${stage}_timing.rpt
    report_timing -delay_type max -max_paths 10 -file ${stage}_paths.rpt
}

proc route_count {report label} {
    set pattern [format {# of %s\.+\s*:\s*([0-9,]+)} $label]
    if {![regexp -nocase $pattern $report -> count]} {return -1}
    return [string map {, ""} $count]
}

proc run_point {here scope variant} {
    set root [file normalize [file join $here ../..]]
    set common_reader rtl_v2/output/result_reader.v
    set files {}
    if {$scope eq "reader"} {
        set top reader_bench
        set paths [list $common_reader dse/result_reader/reader_bench.sv]
    } elseif {$scope eq "npu"} {
        set top npu_core
        set fp [open [file join $root rtl_board/filelist.f] r]
        set paths [split [read $fp] "\n"]
        close $fp
    } else {error "unknown scope $scope"}
    if {$variant ni {whole_shift global_mux grouped_pipe}} {error "unknown variant $variant"}
    set defs [list SYNTHESIS V2_P=8 V2_C=256 V2_W4_DSP_ACC=0]
    if {$variant ne "global_mux"} {lappend defs READER_DSE_TOP}
    if {$variant eq "grouped_pipe"} {lappend defs READER_DSE_GROUPED}
    set count 0
    foreach path $paths {
        set path [string trim $path]
        if {$path eq "" || [regexp {^[+#]} $path]} {continue}
        if {$path eq $common_reader} {
            incr count
            if {$variant ne "global_mux"} {set path dse/result_reader/reader_variants.sv}
        }
        lappend files [file join $root $path]
    }
    if {$count != 1} {error "expected exactly one reader in $scope file list"}
    save_text config.txt "Vivado=[version -short]\ntop=$top\nvariant=$variant\npart=xc7vx690tffg1761-2\nperiod_ns=5.000\ndefines=$defs\nthreads=4\nsources=[join $files \n]"
    set_param general.maxThreads 4
    create_project -in_memory -part xc7vx690tffg1761-2
    add_files -norecurse $files
    foreach f [get_files -quiet *.v] {set_property file_type SystemVerilog $f}
    set_property include_dirs [list [file join $root rtl_v2]] [current_fileset]
    set_property verilog_define $defs [current_fileset]
    set_property top $top [current_fileset]
    add_files -fileset constrs_1 -norecurse [file join $here clock.xdc]
    save_text state.txt synthesis
    synth_design -top $top -mode out_of_context -flatten_hierarchy none
    set clk [get_clocks dse_clk]
    if {[llength $clk] != 1 || [get_property PERIOD $clk] != 5.0} {error "expected a 5 ns clock"}
    save_text state.txt opt_design
    opt_design
    stage_reports opt
    save_text state.txt place_design
    place_design
    stage_reports placed
    report_design_analysis -congestion -file placed_congestion.rpt
    save_text state.txt phys_opt_design
    phys_opt_design
    stage_reports physopt
    save_text state.txt route_design
    set failed [catch {route_design} route_message]
    report_route_status -file route_status.rpt
    if {$failed} {error $route_message}
    set fp [open route_status.rpt r]
    set status [read $fp]
    close $fp
    set total [route_count $status {routable nets}]
    set full [route_count $status {fully routed nets}]
    set errors [route_count $status {nets with routing errors}]
    if {$total <= 0 || $full != $total || $errors != 0} {
        error "incomplete route: routable=$total fully_routed=$full errors=$errors; see route_status.rpt"
    }
    stage_reports routed
    if {$scope eq "npu"} {
        source [file join $here routed_endpoints.tcl]
        npu_routed_diagnostics
    }
    save_text state.txt complete
}

set here [file dirname [file normalize [info script]]]
if {[llength $argv] != 2} {error "expected: scope variant"}
if {[catch {run_point $here {*}$argv} message]} {
    save_text error.txt $::errorInfo
    puts stderr $message
    exit 1
}
exit 0
