run 11207 ns

puts "=== First output before the scoreboard edge ==="
foreach name {out_valid out_row out_col beats} {
    puts "$name = [get_value -radix unsigned /tb_bw/$name]"
}

# 2048-bit vector; the lowest 32 bits are lane 0. Keep every X/Z bit visible.
set acc [get_value -radix bin /tb_bw/out_acc_vec]
puts "TB lane0 ACC[31:0] = [string range $acc end-31 end]"

# Use simulator-returned handles instead of hand-written escaped paths.
current_scope /tb_bw/core
set count 0
foreach ff [get_scopes -regexp {.*capture_q_reg\[out_acc\]\[(15|16|17|18|19|20|21|22|23|24|25|26|27)\].*}] {
    current_scope $ff
    set d [get_objects D]
    puts "$ff  D=[get_value -radix bin $d]"
    incr count
    current_scope /tb_bw/core
}
puts "Matched capture FF scopes = $count"
quit
