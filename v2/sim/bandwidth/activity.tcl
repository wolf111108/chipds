# Run in XSim; environment variables are supplied by power.sh.
proc progress {message} {
    puts "SAIF [clock milliseconds] $message"
    flush stdout
}

# Visit one scope at a time. Using the scope handle avoids globbing escaped
# generate-block/primitive instance names. No recursive get_objects call.
proc collect_scope {scope depth} {
    global pending scope_count object_count
    current_scope $scope
    incr scope_count
    set trace [expr {$depth <= 1 || $scope_count % 500 == 0}]
    if {$trace} {progress "enumerate begin $scope (scope $scope_count)"}
    set objects [get_objects -quiet *]
    set children [get_scopes -quiet *]
    if {$trace} {progress "enumerate end $scope objects=[llength $objects] children=[llength $children]"}
    foreach obj $objects {
        lappend pending $obj
        if {[llength $pending] == 20000} {register_batch}
    }
    incr object_count [llength $objects]
    foreach child $children {collect_scope $child [expr {$depth+1}]}
}

proc register_batch {} {
    global pending
    if {![llength $pending]} {return}
    progress "log_saif begin count=[llength $pending]"
    log_saif $pending
    set pending {}
    progress "log_saif end"
}

proc check_window_counters {expected_list} {
    foreach {name expected} $expected_list {
        set actual [get_value -radix unsigned /tb_bw/$name]
        if {![string is integer -strict $actual] || $actual != $expected} {
            error "Gate/RTL divergence at ${name}: expected $expected, got $actual"
        }
    }
}

set warmup $::env(BW_SAIF_START_NS)
set duration $::env(BW_SAIF_DURATION_NS)
run $warmup ns
if {[info exists ::env(BW_WINDOW_START_COUNTERS)]} {
    check_window_counters $::env(BW_WINDOW_START_COUNTERS)
}
progress "open_saif begin"
open_saif core.saif
progress "open_saif end"
set pending {}
set scope_count 0
set object_count 0
set saved_scope [current_scope]
collect_scope $::env(BW_SAIF_SCOPE) 0
current_scope $saved_scope
register_batch
if {$object_count == 0 || $scope_count < 2} {error "empty or incomplete DUT hierarchy"}
progress "run begin duration_ns=$duration scopes=$scope_count objects=$object_count"
run $duration ns
progress "close_saif begin"
close_saif
set size [file size core.saif]
progress "close_saif end bytes=$size"
if {$size == 0} {error "empty SAIF after close_saif"}
if {[info exists ::env(BW_WINDOW_COUNTERS)]} {
    # The RTL replay supplies a Tcl list of counter names and expected values.
    check_window_counters $::env(BW_WINDOW_COUNTERS)
    puts "WINDOW_PASS"
} else {
    run all
}
quit
