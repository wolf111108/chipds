# XSim 2018.3: inspect first-bank writes of the existing dense 2-tile snapshot.
proc val {path} { return [string tolower [string trim [get_value -radix bin $path]]] }
proc nibble {base} {
    set bits ""
    foreach i {3 2 1 0} { append bits [val [format {%s[%d]} $base $i]] }
    return $bits
}
proc bits_to_int {bits} {
    set value 0
    foreach bit [split $bits ""] { set value [expr {2*$value + $bit}] }
    return $value
}
set fd [open weight.mem r]
set targets {4 9 13 14 19}
foreach k {0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19} {
    if {[gets $fd line] < 0 || ![regexp -nocase {([0-9a-f])$} [string trim $line] -> h]} {error "bad weight.mem row $k"}
    scan $h %x number
    set expected($k) ""
    foreach i {3 2 1 0} { append expected($k) [expr {($number >> $i) & 1}] }
}
close $fd
set dut /tb_bw/core/u_dut
set seen {}
# Driver changes on falling edges (5n ns). Sample before rising edges (5n+2.5 ns).
run 1381 ns
for {set n 0} {$n < 120} {incr n} {
    if {[val /tb_bw/act_we] eq "1" && [val /tb_bw/tile_bank] eq "0"} {
        set addr [val /tb_bw/tile_addr]
        if {![regexp {^[01]+$} $addr]} {error "unknown TB address $addr"}
        set k [bits_to_int $addr]
        if {$k in $targets} {
            set tb [nibble /tb_bw/weight_data]
            set w [nibble $dut/weight_data]
            set we [val $dut/weight_we]
            set bank [val $dut/weight_bank]
            set da [val $dut/weight_addr]
            set ok_addr 0
            if {[regexp {^[01]+$} $da]} {set ok_addr [expr {[bits_to_int $da]==$k}]}
            set ok [expr {$tb eq $expected($k) && $w eq $tb && $we eq "1" && $bank eq "0" && $ok_addr}]
            puts "WRITE k=$k expected=$expected($k) tb=$tb dut=$w dut_we=$we dut_bank=$bank dut_addr=$da match=$ok"
            lappend seen $k
            if {[llength $seen]==[llength $targets]} {break}
        }
    }
    run 5 ns
}
if {$seen ne $targets} {error "incomplete writes: expected $targets, saw $seen"}
puts WRITE_PROBE_COMPLETE
quit
