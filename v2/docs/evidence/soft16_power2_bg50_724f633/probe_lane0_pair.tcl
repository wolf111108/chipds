# Original scoreboard checks the first beat at 11207.5 ns.
run 11207 ns

if {[llength [get_scopes /tb_bw/core/u_dut]] != 1} {
    error "snapshot has no /tb_bw/core/u_dut; check BW_REGISTERED_FIXTURE"
}

foreach name {out_valid out_row out_col beats} {
    set v($name) [get_value -radix unsigned /tb_bw/$name]
}
puts "FIRST_BEAT valid=$v(out_valid) row=$v(out_row) col=$v(out_col) beats=$v(beats)"
if {$v(out_valid) != 1 || $v(out_row) != 7 || $v(out_col) != 0 || $v(beats) != 0} {
    error "not the tile0 plane0 first valid output"
}

proc read_lane0 {signal} {
    set bits ""
    for {set i 31} {$i >= 0} {incr i -1} {
        set path [format {/tb_bw/%s[%d]} $signal $i]
        set b [string tolower [string trim [get_value -radix bin $path]]]
        if {![regexp {^[01xz]$} $b]} {error "cannot read $path, got <$b>"}
        append bits $b
    }
    puts "$signal bits=$bits"
    if {[regexp {[xz]} $bits]} {return "has X/Z"}
    return [format "0x%08X" [expr "0b$bits"]]
}

set acc [read_lane0 out_acc_vec]
set fp  [read_lane0 out_fp32_vec]
puts "LANE0_PAIR acc=$acc fp32=$fp"
quit
