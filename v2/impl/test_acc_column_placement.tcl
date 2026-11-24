# Run with tclsh. This tests the planner without a Vivado installation.
source [file join [file dirname [info script]] acc_column_placement.tcl]

proc expect_error {script pattern} {
    if {![catch {uplevel 1 $script} message] || ![string match $pattern $message]} {
        error "Expected '$pattern', got '$message'"
    }
}

# Model 3,600 sites in 20-site vertical regions, with some sites unavailable.
set sites [dict create]
for {set x 0} {$x < 18} {incr x} {
    for {set y 0} {$y < 200} {incr y} {
        dict set sites DSP48_X${x}Y${y} X[expr {$x/3}]Y[expr {$y/20}]
    }
}
foreach occupied {DSP48_X0Y2 DSP48_X7Y120 DSP48_X13Y77} {
    dict unset sites $occupied
}
set anchors [dict create 8 {0 103}]
set plan [acc_column_placement::plan $sites $anchors 8 256]
if {[dict size $plan] != 256 || [dict get $plan 8] ne {0 103}} {
    error "Unexpected column count or existing LOC moved"
}

set used [dict create]
set regions [dict create]
for {set col 0} {$col < 256} {incr col} {
    lassign [dict get $plan $col] x y0
    set region [dict get $sites DSP48_X${x}Y${y0}]
    dict set regions $region 1
    for {set row 0} {$row < 8} {incr row} {
        set site DSP48_X${x}Y[expr {$y0+$row}]
        if {![dict exists $sites $site] || [dict get $sites $site] ne $region ||
            [dict exists $used $site]} {
            error "Column $col row $row has an illegal or shared site $site"
        }
        dict set used $site 1
    }
}
if {[dict size $used] != 2048 || [dict size $regions] != 60} {
    error "Unexpected DSP or region coverage"
}

# An anchor cannot cross a region boundary or run through an occupied site.
expect_error {acc_column_placement::plan $sites [dict create 0 {0 17}] 8 1} \
    {*cannot form*DSP48_X0Y20}
expect_error {acc_column_placement::plan $sites [dict create 0 {0 0}] 8 1} \
    {*cannot form*DSP48_X0Y2}
set gapped [dict create]
foreach y {0 1 2 3 5 6 7 8} {dict set gapped DSP48_X0Y${y} X0Y0}
expect_error {acc_column_placement::plan $gapped {} 8 1} {*0 free 8-high DSP stacks*}
puts "PASS: 256 stacks, 2048 distinct sites, 1792 adjacent edges, and placement exclusions"
