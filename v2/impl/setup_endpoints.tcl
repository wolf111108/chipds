# Shared STA reporting for the VC709 route and checkpoint flows.
proc slack_summary {timing_report} {
    # Global design summary covers setup, hold and pulse width. Save the negative
    # slack totals as well so that failing runs can be compared at fixed scale.
    set found_header 0
    foreach line [split $timing_report "\n"] {
        if {[string match "*WNS(ns)*WHS(ns)*WPWS(ns)*" $line]} {
            set found_header 1
        } elseif {$found_header && [scan $line "%f %f %d %d %f %f %d %d %f %f %d %d" \
                    wns tns sf st whs ths hf ht wpws tpws pf pt] == 12} {
            if {$st == 0 || $ht == 0} {error "No setup or hold endpoints in timing summary"}
            return [list $wns $tns $sf $whs $ths $hf $wpws $pf]
        }
    }
    error "Missing design timing summary in routed_timing.rpt"
}

# For these single-clock implementations, the design summary counts each
# failing endpoint once. Use that count as the path budget and cross-check
# the distinct pins before publishing the file.
proc report_setup_endpoints {path failing} {
    set report "slack_ns\tstartpoint\tendpoint"
    if {$failing > 0} {
        set seen [dict create]
        set paths [get_timing_paths -delay_type max -slack_lesser_than 0 \
            -nworst 1 -max_paths $failing]
        foreach timing_path $paths {
            set endpoint [get_property ENDPOINT_PIN $timing_path]
            if {$endpoint eq "" || [dict exists $seen $endpoint]} {
                error "Missing or duplicate failing setup endpoint '$endpoint'"
            }
            dict set seen $endpoint 1
            append report "\n[get_property SLACK $timing_path]\t[get_property STARTPOINT_PIN $timing_path]\t$endpoint"
        }
        if {[dict size $seen] != $failing} {
            error "Found [dict size $seen] distinct failing setup endpoints, expected $failing from the design summary"
        }
    }
    write_text $path $report
}
