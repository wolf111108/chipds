# Reuse the routed checkpoints and clock constraints from a run_dse.tcl output directory.
if {[llength $argv] != 1} {
    error "Usage: run_power.tcl <routed DSE directory containing summary.csv>"
}
set out [file normalize [lindex $argv 0]]
set summary [open [file join $out summary.csv] r]
set header [split [gets $summary] ,]
set lines [split [string trim [read $summary]] \n]
close $summary
set fields {case stage part period_ns products_per_cycle dsp48e1 setup_slack_ns hold_slack_ns}
set indices {}
foreach field $fields {
    set index [lsearch -exact $header $field]
    if {$index < 0} { error "Missing $field column in $out/summary.csv" }
    lappend indices $index
}

set cases {}
foreach line $lines {
    if {[string trim $line] eq ""} { continue }
    set columns [split [string trimright $line] ,]
    set row {}
    foreach index $indices { lappend row [lindex $columns $index] }
    lassign $row name stage part period count dsp setup hold
    if {$stage ne "route"} { continue }
    if {![file isfile [file join $out $name route.dcp]]} {
        error "Missing routed checkpoint: $out/$name/route.dcp"
    }
    lappend cases $row
}
if {![llength $cases]} { error "No route rows in $out/summary.csv" }

set rows [list {case,part,period_ns,products_per_cycle,dsp48e1,setup_slack_ns,hold_slack_ns,activity_model,total_on_chip_w,dynamic_w,device_static_w,dynamic_pj_per_product}]
foreach row $cases {
    lassign $row name stage part period count dsp setup hold
    set dir [file join $out $name]
    open_checkpoint [file join $dir route.dcp]
    # Continuous throughput. Data activity uses the same baseline for each top.
    set_switching_activity -default_toggle_rate 12.5 -default_static_probability 0.5
    set_switching_activity -toggle_rate 0 -static_probability 0 [get_ports rst]
    set_switching_activity -toggle_rate 0 -static_probability 1 [get_ports {ce in_valid}]
    set report [file join $dir power_route.rpt]
    report_power -file $report
    close_design

    set fh [open $report r]
    set body [read $fh]
    close $fh
    set watts {}
    foreach label {{Total On-Chip Power} Dynamic {Device Static}} {
        set pattern [format {(?m)^[ \t]*\|[ \t]*%s[ \t]*\(W\)[ \t]*\|[ \t]*(<?)[ \t]*([0-9]+(?:\.[0-9]+)?)[ \t]*\|} $label]
        if {![regexp $pattern $body -> limit value]} {
            error "Could not read $label from $report"
        }
        lappend watts $limit$value
    }
    set dynamic [lindex $watts 1]
    set value [string trimleft $dynamic <]
    set energy [format %.3g [expr {1000.0 * $value * $period / $count}]]
    if {$dynamic ne $value} { set energy <$energy }
    lappend rows [join [concat [list $name $part $period $count $dsp $setup $hold vectorless] $watts [list $energy]] ,]
}

set csv [open [file join $out power_summary.csv] w]
puts $csv [join $rows \n]
close $csv
puts "Power summary: $out/power_summary.csv"
