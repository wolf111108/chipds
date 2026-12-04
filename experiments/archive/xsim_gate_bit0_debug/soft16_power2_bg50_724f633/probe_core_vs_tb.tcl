# Compare the core output ports against the fixture-level vector on the first beat.
run 11207 ns

foreach name {out_valid out_row out_col beats} {
    set v($name) [get_value -radix unsigned /tb_bw/$name]
}
puts "BEAT valid=$v(out_valid) row=$v(out_row) col=$v(out_col) beats=$v(beats)"
if {$v(out_valid) != 1 || $v(out_row) != 7 || $v(out_col) != 0 || $v(beats) != 0} {
    error "not stopped on tile0 / plane0 / beat0"
}

proc read_word {base} {
    set bits ""
    for {set i 31} {$i >= 0} {incr i -1} {
        set path [format {%s[%d]} $base $i]
        if {[catch {get_value -radix bin $path} b]} {error "unreadable $path"}
        set b [string tolower [string trim $b]]
        if {![regexp {^[01xz]$} $b]} {error "cannot read $path, got <$b>"}
        append bits $b
    }
    if {[regexp {[xz]} $bits]} {return $bits}
    return [format "0x%08X" [expr "0b$bits"]]
}

proc report {label base} {
    if {[catch {read_word $base} value]} {
        puts "$label UNRESOLVED $base"
    } else {
        puts "$label $value"
    }
}

foreach signal {out_acc_vec out_fp32_vec} {
    puts "--- $signal ---"
    report "TB  " /tb_bw/$signal
    report "DUT " /tb_bw/core/u_dut/$signal
    report "FIX " /tb_bw/core/$signal
}
quit
