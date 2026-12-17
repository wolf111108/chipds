# Vivado 2018.3, V4 ACC12 post-synthesis netlist, before opt_design.
# The distributed RAM output can pack with the Psum FF in a single slice.
# Buffer every bit of that interface because re-placement changes which
# subset uses the short intra-slice route. No FF or clock constraint changes.
proc buffer_drain {width} {
    set parent u_psum_accum_requant
    set regs [get_cells -hierarchical -filter {NAME =~ u_psum_accum_requant/s1_plane_vec_q_reg* && REF_NAME == FDRE}]
    if {[llength $regs] != $width} {
        error "Found [llength $regs] plane input FFs, expected $width"
    }
    set inputs [dict create]
    foreach reg $regs {
        if {![regexp {s1_plane_vec_q_reg\[([0-9]+)\]$} $reg -> bit] ||
            $bit >= $width || [dict exists $inputs $bit]} {
            error "Unexpected plane FF $reg"
        }
        set d [get_pins -of_objects $reg -filter {REF_PIN_NAME == D}]
        set net [get_nets -of_objects $d]
        if {[llength $d] != 1 || [llength $net] != 1} {error "Bad D net for $reg"}
        dict set inputs $bit [list $d $net]
    }
    set f [open drain_buffers.tsv w]
    puts $f "bit\toriginal_net\tbuffer\toutput_net\tdestination"
    dict for {bit pair} $inputs {
        lassign $pair d net
        set buf [create_cell -reference LUT1 $parent/drain_hold_lut_$bit]
        set_property INIT 2'h2 $buf
        set q [create_net $parent/drain_hold_net_$bit]
        set i0 [get_pins $buf/I0]
        set o [get_pins $buf/O]
        connect_net -net $net -objects $i0
        disconnect_net -net $net -objects $d
        connect_net -net $q -objects [list $o $d]
        set_property DONT_TOUCH true $buf
        if {[get_nets -of_objects $i0] ne $net ||
            [get_nets -of_objects $o] ne $q || [get_nets -of_objects $d] ne $q} {
            error "Connectivity check failed at bit $bit"
        }
        puts $f "$bit\t$net\t$buf\t$q\t$d"
    }
    close $f
    puts "V4_DRAIN_BUFFERS [dict size $inputs]"
}
