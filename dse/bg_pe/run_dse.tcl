# BG PE full-top synthesis/place/route; Vivado 2018.3 / XC7VX690T.
# Usage: run_dse.tcl generated_dir selection period_ns synth|route ?part? ?output_dir?
# selection: micro | array | mac | mixed | full | a8 | all | exact_top
#            compare | compare_full | compare_full_core | w8 | w8_full
# Existing results are reused only when the stored source_sha256 matches the
# generated manifest; otherwise the run aborts instead of mixing versions.
# Per-step wall time goes to timing.csv and timing_summary.txt.
if {[llength $argv] < 4 || [llength $argv] > 6} {
    error "Usage: run_dse.tcl generated_dir selection period_ns synth|route ?part? ?output_dir?"
}
lassign $argv generated selection period stage part output_dir
set here [file dirname [file normalize [info script]]]
set root [file normalize [file join $here ../..]]
set generated [file normalize $generated]
if {$part eq ""} { set part xc7vx690tffg1761-2 }
if {![string is double -strict $period] || $period <= 0 || $stage ni {synth route}} {
    error "Use positive period_ns and synth|route"
}
set fh [open [file join $generated cases.tsv] r]
set all_cases [split [string trim [read $fh]] \n]
close $fh
set cases {}
foreach line $all_cases {
    set values [split $line \t]
    lassign $values name scope boundary wb r c count expected soft gate core
    set keep [expr {$selection eq $name || $selection eq "all"}]
    switch -- $selection {
        micro { set keep [expr {$scope eq "micro" && $boundary eq "products"}] }
        micro2 { set keep [expr {$scope eq "micro" && $boundary eq "products" && $wb == 2 && !$gate}] }
        micro4 { set keep [expr {$scope eq "micro" && $boundary eq "products" && $wb == 4 && !$gate}] }
        array { set keep [expr {$scope eq "array" && $boundary eq "products"}] }
        mac { set keep [expr {$boundary eq "accumulate"}] }
        mixed { set keep [expr {$boundary eq "mixed"}] }
        full { set keep [expr {$boundary eq "full"}] }
        compare { set keep [expr {$scope eq "array" && $r == 8 && !$gate && $boundary eq "products"}] }
        compare_full { set keep [expr {$scope eq "array" && $r == 8 && !$gate && $boundary eq "full"}] }
        compare_full_core {
            set representative [expr {[string match "*_soft" $core] || [string match "*_p2_2_2_2" $core]
                || [string match "*_p4_4" $core] || [string match "*_r2c5" $core]}]
            set keep [expr {$scope eq "array" && $r == 8 && !$gate && $boundary eq "full" && $representative}]
        }
        w8 { set keep [expr {$wb == 8 && $scope eq "array" && $r == 8 && $boundary eq "products"}] }
        w8_full { set keep [expr {$wb == 8 && $scope eq "array" && $r == 8 && $boundary eq "full"}] }
        a8 { set keep [expr {$scope eq "array" && $r == 8 && $boundary eq "products"}] }
    }
    if {$keep} { lappend cases $values }
}
if {![llength $cases]} { error "No matching generated case: $selection" }
set out [file join $here out ${part}_${period}ns_${stage} $selection]
if {$output_dir ne ""} { set out [file normalize $output_dir] }
file mkdir $out

# Version compatibility: never append new measurements to results built from
# different RTL or generator sources.
proc source_hash {path} {
    # Normalized dump of the manifest source_sha256 object; no JSON parser needed.
    set fh [open $path r]
    set inside 0
    set block {}
    while {[gets $fh line] >= 0} {
        if {!$inside} {
            if {[string match {*"source_sha256"*} $line]} { set inside 1 }
            continue
        }
        set trimmed [string trim $line]
        if {[string index $trimmed 0] eq "\}"} { break }
        lappend block $trimmed
    }
    close $fh
    return [join $block ""]
}
set version_hash [source_hash [file join $generated manifest.json]]
if {$version_hash eq ""} {
    error "Cannot read source_sha256 from [file join $generated manifest.json]"
}
if {[file isfile [file join $out manifest.json]]} {
    set prior_hash [source_hash [file join $out manifest.json]]
    if {$prior_hash ne $version_hash} {
        error "Version mismatch in $out: stored results come from different RTL/generator sources. Move the directory aside or choose another selection; refusing to mix versions."
    }
}
file copy -force [file join $generated manifest.json] [file join $out manifest.json]

# Resume support: previous rows are retained for cases that are not rerun.
set summary_path [file join $out summary.csv]
set timing_path [file join $out timing.csv]
set prior_summary {}
set prior_timing {}
foreach {path var} [list $summary_path prior_summary $timing_path prior_timing] {
    if {![file isfile $path]} { continue }
    set fh [open $path r]
    gets $fh ignored
    while {[gets $fh line] >= 0} {
        if {[string trim $line] ne ""} { lappend $var [string trimright $line] }
    }
    close $fh
}
proc prior_stages {rows name} {
    set stages {}
    foreach line $rows {
        lassign [split $line ,] cname cstage
        if {$cname eq $name} { lappend stages $cstage }
    }
    return $stages
}

set selected [open [file join $out selected_cases.txt] w]
foreach values $cases { puts $selected [lindex $values 0] }
close $selected
set csv [open $summary_path w]
puts $csv "case,stage,part,period_ns,products_per_cycle,dsp48e1,lut_cells,ff_cells,carry4,srl_cells,setup_slack_ns,hold_slack_ns,slice_sites,reg_setup_ns,reg_hold_ns"
set timing [open $timing_path w]
puts $timing "case,stage,step,seconds,status"
set failures [open [file join $out failures.csv] w]
puts $failures "case,status"
set meta [open [file join $out run.txt] w]
puts $meta "Vivado [version -short]\nPart $part\nPeriod $period ns\nSelection $selection\nInput/output max 0.5ns min 0ns; uncertainty 0.1ns\nOOC internal block; not board timing closure\nPower: vectorless baseline, not measured board power"
close $meta

set todo {}
set skipped 0
set ran {}
foreach values $cases {
    set name [lindex $values 0]
    set stages [prior_stages $prior_summary $name]
    set complete [expr {[lsearch -exact $stages synth] >= 0}]
    if {$stage eq "route"} {
        set complete [expr {$complete && [lsearch -exact $stages route] >= 0
            && [file isfile [file join $out $name route.dcp]]}]
    }
    if {!$complete} {
        lappend todo $values
        continue
    }
    foreach line $prior_summary {
        if {[lindex [split $line ,] 0] eq $name} { puts $csv $line }
    }
    foreach line $prior_timing {
        if {[lindex [split $line ,] 0] eq $name} { puts $timing $line }
    }
    incr skipped
    puts "SKIP $name (already measured through $stage)"
}
flush $csv
flush $timing
puts "Selection $selection: [llength $cases] case(s), $skipped resumed, [llength $todo] to run"

proc slack {delay internal} {
    if {$internal} {
        set regs [all_registers]
        set paths [get_timing_paths -quiet -from $regs -to $regs -max_paths 1 -delay_type $delay]
    } else {
        set paths [get_timing_paths -quiet -max_paths 1 -delay_type $delay]
    }
    if {![llength $paths]} { return NA }
    return [get_property SLACK [lindex $paths 0]]
}
proc measure {csv dir name stage part period count expected} {
    set dsp [llength [get_cells -quiet -hier -filter {REF_NAME == DSP48E1}]]
    if {$dsp != $expected} { error "$name: expected $expected DSP48E1, got $dsp" }
    set lut [llength [get_cells -quiet -hier -filter {IS_PRIMITIVE && REF_NAME =~ LUT*}]]
    set ff [llength [get_cells -quiet -hier -filter {IS_PRIMITIVE && REF_NAME =~ FD*}]]
    set carry [llength [get_cells -quiet -hier -filter {REF_NAME == CARRY4}]]
    set srl [llength [get_cells -quiet -hier -filter {IS_PRIMITIVE && REF_NAME =~ SRL*}]]
    set slices NA
    if {$stage eq "route"} {
        set slices [llength [lsort -unique [get_sites -quiet -of_objects \
            [get_cells -quiet -hier -filter {IS_PRIMITIVE}] -filter {SITE_TYPE =~ SLICE*}]]]
    }
    puts $csv [join [list $name $stage $part $period $count $dsp $lut $ff $carry $srl \
        [slack max 0] [slack min 0] $slices [slack max 1] [slack min 1]] ,]
    flush $csv
    report_utilization -file [file join $dir utilization_${stage}.rpt]
    report_utilization -hierarchical -file [file join $dir hierarchy_${stage}.rpt]
    report_timing_summary -delay_type min_max -report_unconstrained -file [file join $dir timing_${stage}.rpt]
    check_timing -verbose -file [file join $dir check_timing_${stage}.rpt]
    write_checkpoint -force [file join $dir ${stage}.dcp]
}
proc step {timing name stage label body} {
    set started [clock milliseconds]
    set failed [catch {uplevel 1 $body} reason]
    set elapsed [expr {([clock milliseconds] - $started)/1000.0}]
    puts $timing [join [list $name $stage $label [format %.3f $elapsed] \
        [expr {$failed ? "FAILED" : "OK"}]] ,]
    flush $timing
    if {$failed} { return -code error $reason }
}

foreach values $todo {
    lassign $values name scope boundary wb r c count expected soft gate core
    set dir [file join $out $name]
    file mkdir $dir
    set xdc [file join $dir core.xdc]
    set f [open $xdc w]
    puts $f [format {create_clock -name core_clk -period %s [get_ports clk]} $period]
    puts $f {set_clock_uncertainty 0.1 [get_clocks core_clk]}
    puts $f {set_input_delay -clock core_clk -max 0.5 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
    puts $f {set_input_delay -clock core_clk -min 0.0 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
    puts $f {set_output_delay -clock core_clk -max 0.5 [get_ports -filter {DIRECTION == OUT}]}
    puts $f {set_output_delay -clock core_clk -min 0.0 [get_ports -filter {DIRECTION == OUT}]}
    close $f
    if {[catch {
        create_project -in_memory -part $part
        read_verilog -sv [glob [file join $root rtl bg_pe *.sv]]
        if {$wb == 8} {
            read_verilog -sv [glob [file join $root dse dsp_packing dsp *.sv]]
            foreach source [glob [file join $root dse dsp_packing *.sv]] {
                if {![string match tb_* [file tail $source]]} { read_verilog -sv $source }
            }
        }
        read_verilog -sv [file join $generated ${name}.sv]
        if {$core ne "-"} { read_verilog -sv [file join $generated ${core}.sv] }
        read_xdc $xdc
        step $timing $name synth synth_design {
            synth_design -top $name -part $part -mode out_of_context
        }
        step $timing $name synth measure_synth {
            measure $csv $dir $name synth $part $period $count $expected
        }
        if {$stage eq "route"} {
            step $timing $name route opt_design { opt_design }
            step $timing $name route place_design { place_design }
            step $timing $name route phys_opt_design { phys_opt_design }
            step $timing $name route route_design { route_design }
            step $timing $name route measure_route {
                measure $csv $dir $name route $part $period $count $expected
            }
            step $timing $name route report_drc { report_drc -file [file join $dir drc.rpt] }
        }
    } reason]} {
        set err [open [file join $dir failure.txt] w]
        puts $err $reason
        close $err
        puts $failures "$name,FAIL"
        flush $failures
        puts stderr "FAILED $name: $reason"
    } else {
        lappend ran $name
        puts "DONE $name"
    }
    catch {close_project}
}
close $csv
close $failures
close $timing

# Stage timing statistics and a remaining-work estimate for this selection.
set timing_fh [open $timing_path r]
gets $timing_fh ignored
while {[gets $timing_fh line] >= 0} {
    if {[string trim $line] eq ""} { continue }
    lassign [split $line ,] cname cstage label seconds status
    if {$status ne "OK"} { continue }
    if {[lsearch -exact $ran $cname] < 0} { continue }
    set key $cstage,$label
    if {[info exists sums($key)]} {
        set sums($key) [expr {$sums($key) + $seconds}]
        incr counts($key)
    } else {
        set sums($key) $seconds
        set counts($key) 1
    }
}
close $timing_fh
set report "Timing summary for [file tail $out]\n"
set grand 0.0
foreach key [lsort [array names sums]] {
    set grand [expr {$grand + $sums($key)}]
    append report [format "  %-12s %10.1f s total %8.1f s mean %4d case(s)\n" \
        $key $sums($key) [expr {$sums($key)/$counts($key)}] $counts($key)]
}
set measured [llength $ran]
set completed [expr {$skipped + $measured}]
set average [expr {$measured > 0 ? $grand/$measured : 0.0}]
set remaining [expr {[llength $cases] - $completed}]
append report [format "\nCompleted %d/%d case(s); %d resumed, %d measured this run.\n" \
    $completed [llength $cases] $skipped $measured]
append report [format "Mean %.1f s per measured case; remaining %d case(s) need about %.1f h.\n" \
    $average $remaining [expr {$average*$remaining/3600.0}]]
set summary_fh [open [file join $out timing_summary.txt] w]
puts -nonewline $summary_fh $report
close $summary_fh
puts -nonewline $report
puts "DSE reports: $out"
