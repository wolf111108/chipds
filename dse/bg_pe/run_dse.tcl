# BG PE full-top synthesis/place/route; Vivado 2018.3 / XC7VX690T.
# Usage: run_dse.tcl generated_dir selection period_ns synth|route ?part? ?output_dir?
# selection: micro | array | mac | mixed | full | a8 | all | exact_top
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
        array { set keep [expr {$scope eq "array" && $boundary eq "products"}] }
        mac { set keep [expr {$boundary eq "accumulate"}] }
        mixed { set keep [expr {$boundary eq "mixed"}] }
        full { set keep [expr {$boundary eq "full"}] }
        compare { set keep [expr {$scope eq "array" && $r == 8 && !$gate && $boundary eq "products"}] }
        compare_full { set keep [expr {$scope eq "array" && $r == 8 && !$gate && $boundary eq "full"}] }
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
file copy -force [file join $generated manifest.json] [file join $out manifest.json]
set selected [open [file join $out selected_cases.txt] w]
foreach values $cases { puts $selected [lindex $values 0] }
close $selected
set csv [open [file join $out summary.csv] w]
puts $csv "case,stage,part,period_ns,products_per_cycle,dsp48e1,lut_cells,ff_cells,carry4,srl_cells,setup_slack_ns,hold_slack_ns,slice_sites,reg_setup_ns,reg_hold_ns"
flush $csv
set failures [open [file join $out failures.csv] w]
puts $failures "case,status"
set meta [open [file join $out run.txt] w]
puts $meta "Vivado [version -short]\nPart $part\nPeriod $period ns\nSelection $selection\nInput/output max 0.5ns min 0ns; uncertainty 0.1ns\nOOC internal block; not board timing closure\nPower: vectorless baseline, not measured board power"
close $meta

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

foreach values $cases {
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
        synth_design -top $name -part $part -mode out_of_context
        measure $csv $dir $name synth $part $period $count $expected
        if {$stage eq "route"} {
            opt_design
            place_design
            phys_opt_design
            route_design
            measure $csv $dir $name route $part $period $count $expected
            report_drc -file [file join $dir drc.rpt]
        }
    } reason]} {
        set err [open [file join $dir failure.txt] w]
        puts $err $reason
        close $err
        puts $failures "$name,FAIL"
        flush $failures
        puts stderr "FAILED $name: $reason"
    }
    catch {close_project}
}
close $csv
close $failures
puts "DSE reports: $out"
