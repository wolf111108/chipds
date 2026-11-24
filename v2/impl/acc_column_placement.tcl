# VC709 DSP48E1 placement for the column-shifting ACC array.
# Apply after opt_design. report reads the actual mapped sites after placement.
namespace eval acc_column_placement {
    variable planned [dict create]
}

# OPMODE[0] is the positive shift-select bit on every ACC. Trace all P
# endpoints in a column back to their timing startpoints, across hierarchy.
# This also exposes a controller or reset input bypassing a local register.
proc acc_column_placement::report_shift_controls {p c} {
    set cells [accumulators [get_cells -hierarchical -filter {REF_NAME == DSP48E1}] $p $c]
    set drivers [dict create]
    set single_ff 0
    set local 0
    set csv "col,acc_pins,startpoints,driver_ff,driver_site,acc_clock_regions,ff_in_acc_region"
    for {set col 0} {$col < $c} {incr col} {
        set column {}
        for {set row 0} {$row < $p} {incr row} {
            lappend column [dict get $cells $row,$col]
        }
        set pins [get_pins -of_objects $column -filter {REF_PIN_NAME == "OPMODE[0]"}]
        if {[llength $pins] != $p} {error "Expected $p ACC OPMODE\[0\] pins in column $col"}
        set starts [all_fanin -flat -startpoints_only $pins]
        set regions [lsort -unique [get_property CLOCK_REGION [get_sites -of_objects $column]]]
        set ff ""
        set site ""
        set nearby 0
        if {[llength $starts] == 1 && [get_property CLASS $starts] eq "pin"} {
            set ff [get_cells -quiet -of_objects $starts -filter {REF_NAME =~ FD*}]
            if {[llength $ff] == 1} {
                dict set drivers $ff 1
                incr single_ff
                set site [get_sites -of_objects $ff]
                set nearby [expr {[llength $regions] == 1 && [get_property CLOCK_REGION $site] eq [lindex $regions 0]}]
                incr local $nearby
            }
        }
        append csv "\n$col,[llength $pins],[join $starts |],$ff,$site,[join $regions |],$nearby"
    }
    write_text physopt_acc_shift_controls.csv $csv
    puts "ACC shift: $single_ff/$c columns have a single FF source, [dict size $drivers] distinct FFs, $local columns share their FF's clock region."
    if {$single_ff != $c || [dict size $drivers] != $c} {
        puts "WARNING: Expected one distinct shift control FF per column. Inspect physopt_acc_shift_controls.csv."
    }
}

proc acc_column_placement::accumulators {dsps p c} {
    set cells [dict create]
    set pattern {(^|/)g_pair\[([0-9]+)\][./]g_pack\[([0-9]+)\][./]u_cluster/g_row_acc\[([01])\][./]g_col_acc\[([0-2])\][./]u_acc/u_acc_dsp$}
    foreach cell $dsps {
        if {![regexp $pattern [get_property NAME $cell] -> prefix pair base row offset]} {continue}
        set row [expr {2*$pair + $row}]
        set col [expr {$base + $offset}]
        if {$row >= $p || $col >= $c || [dict exists $cells $row,$col]} {
            error "Unexpected or duplicate ACC at row=$row col=$col: $cell"
        }
        dict set cells $row,$col $cell
    }
    if {[dict size $cells] != $p*$c} {
        error "Matched [dict size $cells] ACC DSP48E1 cells, expected [expr {$p*$c}]. Inspect synthesized names before using column placement."
    }
    return $cells
}

proc acc_column_placement::xy {site} {
    if {![regexp {^DSP48_X([0-9]+)Y([0-9]+)$} $site -> x y]} {
        error "Expected a 7-series DSP48 site, got '$site'"
    }
    return [list $x $y]
}

# Divide a run of usable sites into disjoint P-high stacks. Leave spare sites
# distributed within the run so unconstrained packed multipliers can fit nearby.
proc acc_column_placement::stacks {x bottom length p} {
    set n [expr {$length / $p}]
    set slots {}
    for {set i 0} {$i < $n} {incr i} {
        set y [expr {$bottom + $i*$p + (2*$i+1)*($length-$n*$p)/(2*$n)}]
        lappend slots [list $x $y]
    }
    return $slots
}

# sites maps each legal site name to its clock region. anchors optionally fixes
# the bottom Y of a whole column to respect LOCs already present in the design.
proc acc_column_placement::plan {sites anchors p c} {
    set stacks_by_col [dict create]
    dict for {col anchor} $anchors {
        lassign $anchor x y0
        set region ""
        for {set row 0} {$row < $p} {incr row} {
            set site DSP48_X${x}Y[expr {$y0+$row}]
            if {![dict exists $sites $site] ||
                ($row > 0 && [dict get $sites $site] ne $region)} {
                error "Existing ACC LOC for column $col cannot form a free $p-site stack at $site"
            }
            set region [dict get $sites $site]
            dict unset sites $site
        }
        dict set stacks_by_col $col $anchor
    }

    set columns [dict create]
    dict for {site region} $sites {
        lassign [xy $site] x y
        dict lappend columns [list $region $x] $y
    }
    set candidates {}
    foreach key [lsort -dictionary [dict keys $columns]] {
        lassign $key region x
        set ys [lsort -integer [dict get $columns $key]]
        set bottom [lindex $ys 0]
        set previous $bottom
        foreach y [lrange $ys 1 end] {
            if {$y != $previous+1} {
                lappend candidates {*}[stacks $x $bottom [expr {$previous-$bottom+1}] $p]
                set bottom $y
            }
            set previous $y
        }
        lappend candidates {*}[stacks $x $bottom [expr {$previous-$bottom+1}] $p]
    }

    set count [llength $candidates]
    set needed [expr {$c - [dict size $stacks_by_col]}]
    if {$count < $needed} {error "Found $count free $p-high DSP stacks, need $needed"}
    # Select the same quantiles before changing the traversal: the number of
    # stacks reserved for ACCs in each region stays fixed.
    set by_band [dict create]
    for {set i 0} {$i < $needed} {incr i} {
        set index [expr {(2*$i+1)*$count/(2*$needed)}]
        set stack [lindex $candidates $index]
        lassign $stack x y
        set region [dict get $sites DSP48_X${x}Y${y}]
        if {![regexp {^X([0-9]+)Y([0-9]+)$} $region -> rx ry]} {
            error "Expected a 7-series clock region, got '$region'"
        }
        dict lappend by_band $rx [list $ry $stack]
    }

    # Enter each clock-region X band at the Y end where the last band exited.
    # lsort is stable: stacks within a single region retain their DSP X/Y order.
    set ordered {}
    set direction -increasing
    foreach rx [lsort -integer [dict keys $by_band]] {
        foreach entry [lsort -integer -index 0 $direction [dict get $by_band $rx]] {
            lappend ordered [lindex $entry 1]
        }
        set direction [expr {$direction eq "-increasing" ? "-decreasing" : "-increasing"}]
    }

    set i 0
    for {set col 0} {$col < $c} {incr col} {
        if {[dict exists $stacks_by_col $col]} {continue}
        dict set stacks_by_col $col [lindex $ordered $i]
        incr i
    }
    return $stacks_by_col
}

proc acc_column_placement::apply {p c} {
    variable planned
    set dsps [get_cells -hierarchical -filter {REF_NAME == DSP48E1}]
    set cells [accumulators $dsps $p $c]
    set anchors [dict create]
    set occupied [dict create]
    foreach cell $dsps {
        set loc [get_property LOC $cell]
        if {$loc ne ""} {dict set occupied $loc [get_property NAME $cell]}
    }
    # Existing ACC LOCs establish anchors; other preplaced DSP cells and
    # prohibited/reserved sites remain unavailable to the planner.
    dict for {coord cell} $cells {
        set loc [get_property LOC $cell]
        if {$loc eq ""} {continue}
        lassign [split $coord ,] row col
        lassign [xy $loc] x y
        set anchor [list $x [expr {$y-$row}]]
        if {[dict exists $anchors $col] && [dict get $anchors $col] ne $anchor} {
            error "Incompatible existing LOCs for ACC column $col"
        }
        dict set anchors $col $anchor
    }

    set eligible [get_sites -filter {SITE_TYPE == DSP48E1 && PROHIBIT == 0 && IS_RESERVED == 0}]
    if {![llength $eligible]} {error "No legal DSP48E1 sites on this part"}
    set blocked [dict create]
    set prohibited_bels [get_bels -quiet -of_objects $eligible -filter {PROHIBIT == 1}]
    if {[llength $prohibited_bels]} {
        foreach site [get_sites -of_objects $prohibited_bels] {dict set blocked $site 1}
    }
    set acc_names [dict create]
    dict for {coord cell} $cells {dict set acc_names [get_property NAME $cell] 1}
    set sites [dict create]
    foreach site $eligible {
        if {[dict exists $blocked $site]} {continue}
        if {[dict exists $occupied $site]} {
            if {![dict exists $acc_names [dict get $occupied $site]]} {continue}
        } elseif {[get_property IS_USED $site]} {continue}
        set region [get_property CLOCK_REGION $site]
        if {$region eq ""} {error "DSP site $site has no clock region"}
        dict set sites $site $region
    }
    set by_col [plan $sites $anchors $p $c]
    set planned [dict create]
    set f [open acc_placement_plan.csv w]
    puts $f "row,col,cell,site,clock_region"
    for {set col 0} {$col < $c} {incr col} {
        lassign [dict get $by_col $col] x y
        for {set row 0} {$row < $p} {incr row} {
            set cell [dict get $cells $row,$col]
            set site DSP48_X${x}Y[expr {$y+$row}]
            dict set planned $row,$col $site
            puts $f "$row,$col,[get_property NAME $cell],$site,[dict get $sites $site]"
        }
    }
    close $f
    dict for {coord site} $planned {
        set_property LOC $site [dict get $cells $coord]
    }
    puts "Constrained [dict size $planned] ACC DSP48E1 cells in $c clock-region-local column stacks."
}

proc acc_column_placement::report {p c stage} {
    variable planned
    set cells [accumulators [get_cells -hierarchical -filter {REF_NAME == DSP48E1}] $p $c]
    set f [open acc_adjacency_${stage}.csv w]
    puts $f "col,from_row,to_row,from_site,to_site,delta_x,delta_y,adjacent"
    set edges 0
    set adjacent 0
    set same_x 0
    set max_dx 0
    set max_dy 0
    set mismatches 0
    for {set col 0} {$col < $c} {incr col} {
        for {set row 0} {$row < $p} {incr row} {
            set cell [dict get $cells $row,$col]
            set site [get_sites -quiet -of_objects $cell]
            if {[llength $site] != 1} {error "Expected one physically placed DSP site for $cell at $stage"}
            lassign [xy $site] x y
            if {[dict size $planned] && [dict get $planned $row,$col] ne $site} {incr mismatches}
            if {$row > 0} {
                set dx [expr {$x-$prev_x}]
                set dy [expr {$y-$prev_y}]
                set hit [expr {$dx == 0 && abs($dy) == 1}]
                incr edges
                incr adjacent $hit
                incr same_x [expr {$dx == 0}]
                set max_dx [expr {max($max_dx,abs($dx))}]
                set max_dy [expr {max($max_dy,abs($dy))}]
                puts $f "$col,[expr {$row-1}],$row,$previous,$site,$dx,$dy,$hit"
            }
            set previous $site
            set prev_x $x
            set prev_y $y
        }
    }
    close $f
    set pct [format %.3f [expr {100.0*$adjacent/$edges}]]
    set f [open acc_adjacency_${stage}_summary.csv w]
    puts $f "stage,edges,same_x_edges,adjacent_edges,adjacent_percent,max_abs_dx,max_abs_dy,planned_cells,loc_mismatches"
    puts $f "$stage,$edges,$same_x,$adjacent,$pct,$max_dx,$max_dy,[dict size $planned],$mismatches"
    close $f
    if {$mismatches} {error "$mismatches ACC cells differ from their requested LOCs at $stage"}
}
