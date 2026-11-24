# Run with tclsh. This tests the planner without a Vivado installation.
source [file join [file dirname [info script]] acc_column_placement.tcl]

proc expect_error {script pattern} {
    if {![catch {uplevel 1 $script} message] || ![string match $pattern $message]} {
        error "Expected '$pattern', got '$message'"
    }
}

# Model 3,600 sites in 20-site vertical regions, with some sites unavailable.
set sites [dict create]
set vc709 [dict create]
for {set x 0} {$x < 18} {incr x} {
    for {set y 0} {$y < 200} {incr y} {
        dict set sites DSP48_X${x}Y${y} X[expr {$x/3}]Y[expr {$y/20}]
        dict set vc709 DSP48_X${x}Y${y} X[expr {$x < 7 ? 0 : 1}]Y[expr {$y/20}]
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

# Twelve available stacks, eight selected by quantile. Sampling before sweeping
# gives X1 starts 10,4,6,0; sampling the swept candidates would give 8,4,6,2.
set small [dict create]
foreach x {1 0} {
    for {set y 11} {$y >= 0} {incr y -1} {
        set region_y [lindex {0 2 10} [expr {$y / 4}]]
        dict set small DSP48_X${x}Y${y} X${x}Y${region_y}
    }
}
set selected [acc_column_placement::plan $small {} 2 8]
set expected {{0 0} {0 4} {0 6} {0 10} {1 10} {1 4} {1 6} {1 0}}
for {set col 0} {$col < 8} {incr col} {
    if {[dict get $selected $col] ne [lindex $expected $col]} {
        error "Column $col expected [lindex $expected $col], got [dict get $selected $col]"
    }
}
# A fully anchored plan has no free columns to sample or reorder.
set fixed [acc_column_placement::plan $small $selected 2 8]
dict for {col stack} $selected {
    if {[dict get $fixed $col] ne $stack} {error "Moved anchored column $col"}
}

# Nominal VC709 site geometry. Measure the source DSP of each bottom-row read
# (row 7) for the eight consecutive logical columns served by each drain lane.
set plan [acc_column_placement::plan $vc709 {} 8 256]
set max_span 0
for {set lane 0} {$lane < 32} {incr lane} {
    set ys {}
    for {set slot 0} {$slot < 8} {incr slot} {
        lassign [dict get $plan [expr {8*$lane + $slot}]] x y0
        lappend ys [expr {$y0 + 7}]
    }
    set ys [lsort -integer $ys]
    set span [expr {[lindex $ys end] - [lindex $ys 0]}]
    if {$lane == 12 && $span != 10} {error "Lane 12 bottom-row Y span: $span (expected 10)"}
    set max_span [expr {max($span, $max_span)}]
}
if {$max_span != 30} {error "Worst bottom-row Y span: $max_span (expected 30)"}
puts "PASS: sampled stack set and within-region order preserved; lane 12 Y span 10, worst lane 30"
