# BSC-DSP v2 out-of-context FPGA implementation.
# Maintainer: chipds; version: RTL-STYLE 1.1 / 2026-10-27.
# vivado -mode batch -source scripts/vivado/implement_rtl_v2.tcl
# Optional -tclargs P C period_ns io_max_ns uncertainty_ns use_bram_ip
# Default VC709 core target: P8/C256, 100MHz; this is a budget, not Fmax.
set repo_dir [file normalize [file join [file dirname [info script]] ../..]]
set part xc7vx690tffg1761-2
set p 8
set c 256
set period_ns 10.0
set io_max_ns 2.0
set uncertainty_ns 0.2
set use_bram_ip 0
foreach name {p c period_ns io_max_ns uncertainty_ns use_bram_ip} value $argv {
    if {$value ne ""} {set $name $value}
}
if {$p ni {2 4 8} || ![string is integer -strict $c] ||
    $c < 16 || $c > 256 || $c % 16 != 0} {
    error "Legal profile: P=2/4/8; C=16..256, multiple of 16"
}
foreach name {period_ns io_max_ns uncertainty_ns} {
    if {![string is double -strict [set $name]] || [set $name] < 0} {
        error "Nonnegative numeric budget required: $name"
    }
}
if {$period_ns <= 2*$io_max_ns + $uncertainty_ns} {
    error "I/O budgets and uncertainty consume the requested period"
}
if {$use_bram_ip ni {0 1}} {error "use_bram_ip must be 0 or 1"}
set report_dir [file join $repo_dir build rtl_v2_${p}x${c}_bram${use_bram_ip}]
file mkdir $report_dir
# No false paths or multicycle paths are introduced. Reset is synchronous
# and remains a normally timed input. Clocks are ideal before placement;
# route_design/report_timing use the implemented clock network.
if {$use_bram_ip} {
    create_project -in_memory -part $part
    set_property target_language Verilog [current_project]
    set chipds_bram_source_only 1
    source [file join $repo_dir scripts vivado create_bram_ip.tcl]
    chipds_create_bram_ip [file join $report_dir ip]
}
set sources {}
set stream [open [file join $repo_dir rtl_v2 filelist_v2.f] r]
foreach line [split [read $stream] \n] {
    set line [string trim $line]
    if {$line eq "" || [string match "#*" $line] ||
        [string match "+incdir+*" $line]} {continue}
    lappend sources [file join $repo_dir $line]
}
close $stream
read_verilog -sv -include_dirs [list [file join $repo_dir rtl_v2]] \
    -define [list SYNTHESIS V2_P=$p V2_C=$c V2_USE_DSP48E1=1 V2_USE_BRAM_IP=$use_bram_ip] $sources
synth_design -top bsc_accel_v2 -part $part -mode out_of_context
create_clock -name core_clk -period $period_ns [get_ports clk]
set_clock_uncertainty $uncertainty_ns [get_clocks core_clk]
set timed_inputs [get_ports -filter {DIRECTION == IN && NAME != clk}]
set timed_outputs [get_ports -filter {DIRECTION == OUT}]
set_input_delay -clock core_clk -max $io_max_ns $timed_inputs
set_input_delay -clock core_clk -min 0.0 $timed_inputs
set_output_delay -clock core_clk -max $io_max_ns $timed_outputs
set_output_delay -clock core_clk -min 0.0 $timed_outputs
set expected_dsp [expr {$p*$c/4}]
set actual_dsp [llength [get_cells -hierarchical -filter {REF_NAME == DSP48E1}]]
if {$actual_dsp != $expected_dsp} {
    error "DSP count expected $expected_dsp observed $actual_dsp"
}
report_utilization -file [file join $report_dir utilization_synth.rpt]
report_drc -file [file join $report_dir drc_synth.rpt]
# Both inferred and generated memory backends require actual resource/STA
# review. A passing behavioral simulation alone is not board acceptance.
opt_design
place_design
phys_opt_design
route_design
report_timing_summary -delay_type min_max -report_unconstrained \
    -file [file join $report_dir timing_routed.rpt]
report_utilization -file [file join $report_dir utilization_routed.rpt]
report_drc -file [file join $report_dir drc_routed.rpt]
write_checkpoint -force [file join $report_dir bsc_accel_v2_routed.dcp]

