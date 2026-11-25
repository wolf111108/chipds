run 11207 ns

puts "=== TB signal vs FF pins, bit by bit ==="
set acc [get_value -radix bin /tb_bw/out_acc_vec]
puts "bin string length = [string length $acc]"

current_scope /tb_bw/core
foreach b {14 15 16 17 18 19 20 21 22 23 24} {
    set tb [get_value -radix bin "/tb_bw/out_acc_vec\[$b\]"]
    set pattern [format {.*capture_q_reg\[out_acc\]\[%d\].*} $b]
    set ff [get_scopes -regexp $pattern]
    current_scope $ff
    set d [get_value -radix bin [get_objects D]]
    set q [get_value -radix bin [get_objects Q]]
    puts [format "bit %2d  TB=%s  FF.D=%s  FF.Q=%s  (%s)" $b $tb $d $q [string trim $ff]]
    current_scope /tb_bw/core
}
quit
