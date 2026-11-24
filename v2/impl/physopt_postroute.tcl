# EN: Re-run post-route phys_opt_design on an existing routed VC709 checkpoint.
# CN: 在已有的布线后检查点 DCP 上重新执行布线后 phys_opt_design。
# Usage: vivado -mode batch -source v2/impl/physopt_postroute.tcl \
#          -tclargs <out_dir> <source_dcp> <directive> <shared_words>
# Defaults: directive ExploreWithHoldFix, shared_words 183552.
# The output directory keeps preroute, physopt_postroute and routed reports
# with the same names as v2/impl/route.tcl, so two runs can be compared file
# by file. A timed-out run keeps every report written so far.
set out [lindex $argv 0]
set source_dcp [expr {[llength $argv] > 1 ? [lindex $argv 1] : "v2_buffered_registered_routed.dcp"}]
set directive [expr {[llength $argv] > 2 ? [lindex $argv 2] : "ExploreWithHoldFix"}]
set shared_words [expr {[llength $argv] > 3 ? [lindex $argv 3] : 183552}]
if {$out eq ""} {error "Expected: <out_dir> <source_dcp> ?directive? ?shared_words?"}
if {![file isfile $source_dcp]} {error "Missing routed checkpoint: $source_dcp"}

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
proc slack_summary {timing_report} {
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
}

set source_dcp [file normalize $source_dcp]
file mkdir $out
cd $out
set_param general.maxThreads 4
open_checkpoint $source_dcp
set top [get_property TOP [current_design]]
write_text config.txt [join [list "tool=[version -short]" "source_dcp=$source_dcp" \
    "top=$top" "directive=$directive" "threads=4"] "\n"]

if {[llength [get_clocks -quiet core_clk]] != 1} {
    error "Missing core_clk constraint in the checkpoint"
}
write_text stage.txt physopt_postroute
stage_reports preroute
phys_opt_design -directive $directive
stage_reports physopt_postroute
report_route_status -file route_status.rpt
set route_report [read_text route_status.rpt]
set total [route_count $route_report "routable nets"]
set full [route_count $route_report "fully routed nets"]
set errors [route_count $route_report "nets with routing errors"]
if {$total <= 0 || $full != $total || $errors != 0} {
    error "Incomplete route after phys_opt: routable=$total fully_routed=$full errors=$errors"
}

write_text stage.txt postroute_reports
stage_reports routed
report_utilization -hierarchical -file routed_hierarchy.rpt
report_buffer_bram routed $shared_words
report_drc -file routed_drc.rpt
report_high_fanout_nets -max_nets 30 -file routed_fanout.rpt
registered_path_reports
write_checkpoint -force ${top}_physopt_routed.dcp
lassign [slack_summary [read_text routed_timing.rpt]] wns tns sf whs ths hf wpws pf
set dsp_count [llength [get_cells -quiet -hierarchical -filter {REF_NAME == DSP48E1}]]
write_text summary.csv "top,directive,dsp48e1,full_nets,route_errors,wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing\n$top,$directive,$dsp_count,$full,$errors,$wns,$tns,$sf,$whs,$ths,$hf,$wpws,$pf"
if {$sf || $hf || $pf} {
    write_text stage.txt physopt_timing_failed
    error "phys_opt, timing missed: WNS=$wns WHS=$whs WPWS=$wpws ns (summary.csv)"
}
write_text stage.txt complete
puts "PHYSOPT_PASS WNS=$wns WHS=$whs WPWS=$wpws ns"
