# Usage: vivado -mode batch -source audit_bare_inputs.tcl -tclargs routed.dcp output_dir
if {[llength $argv] != 2} {error "Expected routed.dcp output_dir"}
lassign $argv dcp out
open_checkpoint $dcp
if {[get_property TOP [current_design]] ne "v2_gemm_core"} {error "Expected bare core"}
file mkdir $out
set f [open [file join $out input_fanout.tsv] w]
puts $f "port\tendpoint\thold_ns\tsetup_ns"
foreach pattern {cfg_exp* weight_we weight_addr* weight_bank* weight_data*} {
    set ports [get_ports $pattern]
    if {![llength $ports]} {error "Missing $pattern"}
    foreach port $ports {
        set endpoints [dict create]
        foreach type {min max} {
            set paths [get_timing_paths -quiet -from $port -delay_type $type -max_paths 16384 -nworst 1]
            if {![llength $paths] || [llength $paths] >= 16384} {error "Empty or truncated $port $type"}
            foreach path $paths {
                dict set endpoints [get_property ENDPOINT_PIN $path] $type [get_property SLACK $path]
            }
        }
        dict for {pin values} $endpoints {
            puts $f [join [list $port $pin [dict get $values min] [dict get $values max]] "\t"]
        }
    }
}
close $f

# Resolve the actual connected nets from routed IA BRAM pins; phys_opt can
# rename individual copies of the read enable.
set sinks [get_pins -hier -filter {NAME =~ "*u_mm_tile_ram_act/*/ENBWREN"}]
if {![llength $sinks]} {error "Missing IA BRAM enable pins"}
set f [open [file join $out ia_read_enable.tsv] w]
puts $f "net\tdirection\tpin\tlocation"
set nets [get_nets -segments -of_objects $sinks]
foreach pin [get_pins -leaf -of_objects $nets] {
    set cell [get_cells -of_objects $pin]
    set net [get_nets -of_objects $pin]
    puts $f [join [list $net [get_property DIRECTION $pin] $pin [get_property LOC $cell]] "\t"]
}
close $f
report_timing -to $sinks -delay_type max -max_paths 20 -file [file join $out ia_read_setup.rpt]
close_design
