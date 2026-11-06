# vivado -mode batch -source dse/dsp_packing/run_dse.tcl -tclargs all 5.0 synth
set here [file dirname [file normalize [info script]]]
set select all
set period 5.0
set stage synth
set part xc7vx690tffg1761-2
if {[llength $argv] > 4} {
    error "Usage: run_dse.tcl ?case|all|expanded|table? ?period_ns? ?synth|route? ?part?"
}
foreach key {select period stage part} value $argv {
    if {$value ne ""} { set $key $value }
}
if {![string is double -strict $period] || $period <= 1.0 || $stage ni {synth route}} {
    error "Use a clock period >1 ns and stage synth or route"
}

# Fixed top module       products_per_cycle expected_DSP
set cases {
    {soft_1x1                1 0}
    {soft_2x2                4 0}
    {pack_2x2                4 1}
    {soft_3x2                6 0}
    {hybrid_3x2              6 1}
    {overpack_a_fabric       6 1}
    {overpack_a_dsp_add      6 1}
    {overpack_a_dsp_sub      6 1}
    {overpack_b_fabric       6 1}
    {overpack_b_dsp_add      6 1}
    {soft_4x2                   8 0}
    {overpack_4x2_fabric        8 1}
    {overpack_4x2_dsp_add       8 1}
    {multi_pack_4x2             8 2}
    {soft_6x2                  12 0}
    {overpack_6x2_fabric       12 1}
    {overpack_6x2_dsp_add      12 1}
    {multi_pack_6x2            12 3}
    {soft_8x2                  16 0}
    {overpack_8x2_fabric       16 1}
    {overpack_8x2_dsp_add      16 1}
    {multi_pack_8x2            16 4}
    {dual_3x2_add              12 2}
    {dual_3x2_sub              12 2}
    {dual_3x2_hybrid           12 2}
    {dual_4x2_add              16 2}
    {dual_4x2_fabric           16 2}
}
set expanded_names {
    soft_4x2
    overpack_4x2_fabric
    overpack_4x2_dsp_add
    multi_pack_4x2
    soft_6x2
    overpack_6x2_fabric
    overpack_6x2_dsp_add
    multi_pack_6x2
    soft_8x2
    overpack_8x2_fabric
    overpack_8x2_dsp_add
    multi_pack_8x2
    dual_3x2_add
    dual_3x2_sub
    dual_3x2_hybrid
    dual_4x2_add
    dual_4x2_fabric
}
# Pure packing compositions used in the 4/6/8/12/16 products/cycle matrix.
# Hybrid soft+DSP rows do not belong to a single packing-size column.
set table_names {}
foreach row $cases {
    set candidate [lindex $row 0]
    if {$candidate ni {soft_1x1 hybrid_3x2 dual_3x2_hybrid}} {
        lappend table_names $candidate
    }
}
set names {}
foreach row $cases { lappend names [lindex $row 0] }
if {$select ni {all expanded table} && $select ni $names} {
    error "Unknown case $select. Choose all, expanded, table or one of: $names"
}
set output [file join $here out ${part}_${period}ns_${stage} $select]
file mkdir $output
set csv [open [file join $output summary.csv] w]
puts $csv "case,stage,part,period_ns,products_per_cycle,dsp48e1,lut_cells,ff_cells,carry4,srl_cells,setup_slack_ns,hold_slack_ns,slice_sites"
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
    set slices NA
    if {$stage eq "route"} {
        # Sites are unique: LUT, FF and CARRY4 sharing a Slice count once.
        set slices [llength [get_sites -quiet -of_objects \
            [get_cells -quiet -hier -filter {IS_PRIMITIVE}] \
            -filter {SITE_TYPE =~ SLICE*}]]
    }
    puts $csv [join [concat [list $name $stage $part $period $count $dsp $lut $ff $carry $srl] $slacks [list $slices]] ,]
    flush $csv
    report_utilization -file [file join $dir utilization_${stage}.rpt]
    report_timing_summary -delay_type min_max -report_unconstrained \
        -file [file join $dir timing_${stage}.rpt]
    write_checkpoint -force [file join $dir ${stage}.dcp]
}

foreach spec $cases {
    lassign $spec name count expected
    if {$select eq "expanded"} {
        if {$name ni $expanded_names} { continue }
    } elseif {$select eq "table"} {
        if {$name ni $table_names} { continue }
    } elseif {$select ne "all" && $select ne $name} { continue }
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
    read_verilog -sv [glob [file join $here dsp *.sv]]
    # Composition tops instantiate existing fixed modules. Read all design sources;
    # synth_design still elaborates only the selected top and its dependencies.
    foreach source [lsort [glob [file join $here *.sv]]] {
        if {![string match "tb_*" [file tail $source]]} {
            read_verilog -sv $source
        }
    }
    read_xdc $xdc
    synth_design -top $name -part $part -mode out_of_context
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
