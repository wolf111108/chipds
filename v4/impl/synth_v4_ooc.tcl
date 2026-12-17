# Vivado 2018.3, run from a build directory.
# -tclargs <weight|psum|serial|snapshot_rzg> <output_directory>
if {[llength $argv] != 2} {
    error "Expected a target and output directory"
}
lassign $argv target out
set out [file normalize $out]
file mkdir $out
set repo [file normalize [file join [file dirname [info script]] ../..]]
set_param general.maxThreads 8
set defs {}
switch -- $target {
    weight { set top v4_weight_ram }
    psum { set top v4_psum_accum_requant }
    serial { set top v4_gemm_core }
    snapshot_rzg {
        set top v4_gemm_core
        set defs {V2_ACC_SNAPSHOT V2_ROW_ZERO_GATE}
    }
    default { error "Unknown V4 target: $target" }
}
if {$top eq "v4_gemm_core"} {
    set f [open $repo/v4/rtl/files.f r]
    while {[gets $f name] >= 0} {
        if {[string trim $name] ne ""} { read_verilog -sv [file join $repo $name] }
    }
    close $f
} else {
    read_verilog -sv $repo/v4/rtl/$top.sv
}
set cmd [list synth_design -top $top -part xc7vx690tffg1761-2 -mode out_of_context]
foreach d $defs { lappend cmd -verilog_define $d }
{*}$cmd
create_clock -name clk -period 5.000 [get_ports clk]
set_clock_uncertainty 0.200 [get_clocks clk]
report_utilization -file $out/synth_util.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file $out/synth_hierarchy.rpt
report_timing_summary -delay_type min_max -file $out/synth_timing.rpt

# Inspect the physical enable nets of the inferred BRAMs, including RAMB18 tails.
set f [open $out/bram_ports.tsv w]
puts $f "cell\tprimitive\tread_width_A\tread_width_B\tENARDEN\tENBWREN"
foreach m [get_cells -hierarchical -filter {REF_NAME =~ RAMB*}] {
    set values [list $m [get_property REF_NAME $m] [get_property READ_WIDTH_A $m] [get_property READ_WIDTH_B $m]]
    foreach pin {ENARDEN ENBWREN} {
        set p [get_pins -of_objects $m -filter "REF_PIN_NAME == $pin"]
        lappend values [get_nets -of_objects $p]
    }
    puts $f [join $values "\t"]
}
close $f
if {$top ne "v4_gemm_core"} {
    # Expose the enable logic for inspection without a full device netlist.
    write_verilog -force -mode funcsim $out/${top}_funcsim.v
}
puts "V4_SYNTH_DONE target=$target"
