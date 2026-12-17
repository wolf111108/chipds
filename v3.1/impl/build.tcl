# Run from an empty output directory. No bitstream or programming.
set impl [file dirname [file normalize [info script]]]
set root [file normalize [file join $impl ../..]]
set_param general.maxThreads 8
create_project v31 ./project -part xc7vx690tffg1761-2
source [file join $impl gen_ip.tcl]
set files [list]
foreach f {mm_tile_ram v2_pe_dsp v2_pe_acc v2_drain_enable_ff} {
    lappend files [file join $root v2 rtl $f.sv]
}
set core_dir [file normalize [file join [pwd] core_rtl]]
puts [exec bash [file join $impl prepare_core.sh] $core_dir]
lappend files {*}[glob [file join $core_dir *.sv]]
lappend files {*}[glob [file join $root v3.1 rtl *.sv]]
lappend files [file join $impl v31_vc709.sv]
add_files -norecurse $files
add_files -fileset constrs_1 -norecurse [file join $impl vc709.xdc]
set_property top v31_vc709 [current_fileset]
set_property verilog_define {V2_SOFT16_PLANE V2_ACC_SNAPSHOT V2_ROW_ZERO_GATE} [current_fileset]
update_compile_order -fileset sources_1
launch_runs synth_1 -jobs 3
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {error "synthesis failed"}
open_run synth_1
report_utilization -hierarchical -file synth_hierarchy.rpt
opt_design
place_design -directive Explore
phys_opt_design -directive AggressiveExplore
route_design -directive Explore

# Retain each attempt, including the exact paths for endpoint attribution.
proc capture_route {dir} {
    file mkdir $dir
    write_checkpoint [file join $dir routed.dcp]
    report_route_status -file [file join $dir routed_status.rpt]
    report_timing_summary -delay_type min_max -report_unconstrained -file [file join $dir routed_timing.rpt]
    foreach type {max min} {
        set slack($type) [get_property SLACK [get_timing_paths -delay_type $type -max_paths 1]]
        if {$slack($type) < 0} {
            set paths [get_timing_paths -delay_type $type -slack_lesser_than 0 -nworst 1 -max_paths 50000]
            set fp [open [file join $dir failing_$type.tsv] w]
            foreach s [get_property STARTPOINT_PIN $paths] e [get_property ENDPOINT_PIN $paths] v [get_property SLACK $paths] {
                puts $fp "$v\t$s\t$e"
            }
            close $fp
        }
    }
    puts "ROUTE $dir WNS=$slack(max) WHS=$slack(min)"
    return [list $slack(max) $slack(min)]
}
lassign [capture_route first] wns whs
if {$wns < 0 || $whs < 0} {
    if {$whs < 0} {
        phys_opt_design -directive ExploreWithHoldFix
    } else {
        phys_opt_design -directive Explore
    }
    route_design -directive Explore
    capture_route .
} else {
    foreach f {routed.dcp routed_status.rpt routed_timing.rpt} {
        file copy [file join first $f] $f
    }
}
report_utilization -hierarchical -file routed_hierarchy.rpt
report_clocks -file clocks.rpt
report_drc -file drc.rpt
report_power -file vectorless_power.rpt
if {[llength [get_timing_paths -delay_type max -slack_lesser_than 0]] ||
    [llength [get_timing_paths -delay_type min -slack_lesser_than 0]]} {
    error "negative timing slack; inspect routed_timing.rpt"
}
