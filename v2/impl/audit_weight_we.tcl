# Compare the bare L64 weight_we -> wr_en_q/D paths (one per 32 columns).
# vivado -mode batch -source audit_weight_we.tcl -tclargs checkpoint output_directory
if {[llength $argv] != 2} {error "Expected routed.dcp output_directory"}
lassign $argv dcp out
open_checkpoint $dcp
if {[get_property TOP [current_design]] ne "v2_gemm_core"} {error "Expected bare core"}
set port [get_ports weight_we]
set pins [get_pins -hier -filter {NAME =~ "*g_weight_group*.wr_en_q_reg/D"}]
set weight_bits [llength [get_ports -filter {DIRECTION == IN && NAME =~ "weight_data*"}]]
set groups [expr {($weight_bits + 127) / 128}]
if {$groups == 0 || [llength $pins] != $groups} {
    error "Expected $groups weight write-enable D pins, got [llength $pins]"
}
file mkdir $out
set table [open [file join $out weight_we.tsv] w]
puts $table "pin\tsite\tbel\thold_ns\tsetup_ns\tmin_data_delay_ns"
foreach pin [lsort $pins] {
    set name [get_property NAME $pin]
    if {![regexp {g_weight_group\[([0-9]+)\]} $name -> group]} {error "Unexpected endpoint $name"}
    set cell [get_cells -of_objects $pin]
    foreach type {min max} {
        set path [get_timing_paths -from $port -to $pin -delay_type $type -max_paths 1]
        if {[llength $path] != 1} {error "Missing $type path to $name"}
        set slack($type) [get_property SLACK $path]
        if {$type eq "min"} {set delay [get_property DATAPATH_DELAY $path]}
        report_timing -from $port -to $pin -delay_type $type -max_paths 1 \
            -path_type full_clock_expanded -input_pins -file [file join $out group_${group}_${type}.rpt]
    }
    puts $table [join [list $name [get_property LOC $cell] [get_property BEL $cell] \
        $slack(min) $slack(max) $delay] "\t"]
}
close $table
close_design
