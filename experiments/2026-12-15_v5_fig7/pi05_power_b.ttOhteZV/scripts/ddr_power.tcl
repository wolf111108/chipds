# One checkpoint and one SAIF read for both reports. The original procedure
# puts activity.rpt beside the SAIF, which is on local scratch.
set out [pwd]
set scratch [file dirname [lindex $argv 1]]
cd [file join $out baseline]
source [file join $::env(SRC) power.tcl]
file rename [file join $scratch activity.rpt] [file join $scratch before.rpt]
report_switching_activity -file ports.rpt [get_ports ddr3_*]
cd $out
set status [open stage.txt w]
puts $status "annotating"
close $status
set f [open ddr_rates.txt r]
set rates [dict create]
while {[gets $f row] >= 0} {
    lassign $row name rate p1
    if {![regexp {^ddr3_(dq|dqs_p|dqs_n|dm)\[[0-9]+\]$} $name] ||
        [dict exists $rates $name]} {error "Unexpected pin $name"}
    if {[string match {ddr3_dqs_n*} $name]} {continue}
    set obj [get_ports $name]
    if {[llength $obj] != 1 || [get_property NAME $obj] ne $name} {error "Ambiguous pin $name"}
    dict set rates $name [list $rate $p1]
}
close $f
if {[dict size $rates] > 80} {error "Unexpected DDR constraints"}
# Only modify pads that did not take SAIF data. Preserve internal I/O enables.
set f [open baseline/ports.rpt r]
set applied 0
while {[gets $f row] >= 0} {
    set name [lindex [split $row :] 0]
    if {![dict exists $rates $name]} {continue}
    if {[string first "(S)" $row] >= 0} {
        puts "Preserving SAIF $name"
        continue
    }
    lassign [dict get $rates $name] rate p1
    set_switching_activity -signal_rate $rate -static_probability $p1 [get_ports $name]
    incr applied
}
close $f
puts "Independent driven ports [dict size $rates], applied $applied"
cd [file join $out annotated]
report_power -hier power -hierarchical_depth 6 -file power.rpt
report_switching_activity -file ports.rpt [get_ports ddr3_*]
report_switching_activity -file [file join $scratch after.rpt] $nets
puts "DDR_POWER_COMPLETE $applied"
