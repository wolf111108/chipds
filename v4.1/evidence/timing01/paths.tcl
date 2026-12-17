set_param general.maxThreads 8
open_checkpoint [lindex $argv 0]
set paths [get_timing_paths -delay_type max -slack_lesser_than 0 -max_paths 20000 -nworst 1]
set f [open paths.tsv w]
foreach s [get_property STARTPOINT_PIN $paths] e [get_property ENDPOINT_PIN $paths] v [get_property SLACK $paths] {
 puts $f "$v\t$s\t$e"
}
close $f
puts "EXPORTED [llength $paths]"
report_timing -of_objects [lrange $paths 0 9] -file worst.rpt
check_timing -verbose -file check_timing.rpt
