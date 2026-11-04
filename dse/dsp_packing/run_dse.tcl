# vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs all 5.0 synth
set here [file dirname [file normalize [info script]]]
set select all
set period 5.0
set stage synth
set part xc7vx690tffg1761-2
if {[llength $argv] > 4} {
    error "Usage: run_dse.tcl ?case|all? ?period_ns? ?synth|route? ?part?"
}
foreach key {select period stage part} value $argv {
    if {$value ne ""} { set $key $value }
}
if {![string is double -strict $period] || $period <= 1.0 || $stage ni {synth route}} {
    error "Use a clock period >1 ns and stage synth or route"
}

# case                  ROWS COLS MODE LAYOUT expected_DSP
set cases {
    {soft_1x1                1 1 0 0 0}
    {soft_2x2                2 2 0 0 0}
    {pack_2x2                2 2 1 0 1}
    {soft_3x2                3 2 0 0 0}
    {hybrid_3x2              3 2 2 0 1}
    {overpack_a_fabric       3 2 3 0 1}
    {overpack_a_dsp_add      3 2 4 0 1}
    {overpack_a_dsp_sub      3 2 5 0 1}
    {overpack_b_fabric       3 2 3 1 1}
    {overpack_b_dsp_add      3 2 4 1 1}
}
set names {}
foreach row $cases { lappend names [lindex $row 0] }
if {$select ne "all" && $select ni $names} {
    error "Unknown case $select. Choose all or one of: $names"
}
set output [file join $here out ${part}_${period}ns_${stage} $select]
file mkdir $output
set csv [open [file join $output summary.csv] w]
puts $csv "case,stage,part,period_ns,products_per_cycle,dsp48e1,lut_cells,ff_cells,carry4,srl_cells,setup_slack_ns,hold_slack_ns"
set metadata [open [file join $output run.txt] w]
puts $metadata "Vivado [version -short]\nPart $part\nClock $period ns\nInput and output delay max 0.5 ns, min 0 ns\nClock uncertainty 0.1 ns"
close $metadata

proc measure {csv name stage part period count expected dir} {
    set dsp [llength [get_cells -quiet -hier -filter {REF_NAME == DSP48E1}]]
    if {$dsp != $expected} {
        error "$name ($stage): expected $expected DSP48E1 instances, found $dsp"
    }
    set lut [llength [get_cells -quiet -hier -filter {IS_PRIMITIVE && REF_NAME =~ LUT*}]]
    set ff [llength [get_cells -quiet -hier -filter {IS_PRIMITIVE && REF_NAME =~ FD*}]]
    set carry [llength [get_cells -quiet -hier -filter {REF_NAME == CARRY4}]]
    set srl [llength [get_cells -quiet -hier -filter {IS_PRIMITIVE && REF_NAME =~ SRL*}]]
    set slacks {}
    foreach delay {max min} {
        set paths [get_timing_paths -quiet -max_paths 1 -delay_type $delay]
        lappend slacks [expr {[llength $paths] ? [get_property SLACK [lindex $paths 0]] : "NA"}]
    }
    puts $csv [join [concat [list $name $stage $part $period $count $dsp $lut $ff $carry $srl] $slacks] ,]
    flush $csv
    report_utilization -file [file join $dir utilization_${stage}.rpt]
    report_timing_summary -delay_type min_max -report_unconstrained \
        -file [file join $dir timing_${stage}.rpt]
    write_checkpoint -force [file join $dir ${stage}.dcp]
}

foreach spec $cases {
    lassign $spec name rows cols mode layout expected
    if {$select ne "all" && $select ne $name} { continue }
    set dir [file join $output $name]
    file mkdir $dir
    set xdc [file join $dir core.xdc]
    set fh [open $xdc w]
    puts $fh [format {create_clock -name core_clk -period %s [get_ports clk]} $period]
    puts $fh {set_clock_uncertainty 0.1 [get_clocks core_clk]}
    puts $fh {set_input_delay -clock core_clk -max 0.5 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
    puts $fh {set_input_delay -clock core_clk -min 0.0 [get_ports -filter {DIRECTION == IN && NAME != clk}]}
    puts $fh {set_output_delay -clock core_clk -max 0.5 [get_ports -filter {DIRECTION == OUT}]}
    puts $fh {set_output_delay -clock core_clk -min 0.0 [get_ports -filter {DIRECTION == OUT}]}
    close $fh

    create_project -in_memory -part $part
    read_verilog -sv [file join $here packing.sv]
    read_xdc $xdc
    set params [list ROWS=$rows COLS=$cols MODE=$mode LAYOUT=$layout HARD=1]
    synth_design -top dsp_packing_dse -part $part -mode out_of_context -generic $params
    set count [expr {$rows*$cols}]
    measure $csv $name synth $part $period $count $expected $dir
    if {$stage eq "route"} {
        opt_design
        place_design
        phys_opt_design
        route_design
        measure $csv $name route $part $period $count $expected $dir
        report_drc -file [file join $dir drc.rpt]
    }
    close_project
}
close $csv
puts "DSE reports: $output"
