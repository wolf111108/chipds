# Vivado 2018.3 post-route OOC SAIF power report for v3_gemm_core.
# Usage: vivado -mode batch -nojournal -nolog -source v3_power.tcl -tclargs <dcp> <saif> <out_dir>
lassign $argv checkpoint saif_file out_dir
file mkdir $out_dir
open_checkpoint $checkpoint

read_saif -strip_path tb_v3_pi05_stream/core $saif_file

set report [report_power -hier power -hierarchical_depth 4 -return_string]
set f [open [file join $out_dir power.rpt] w]
puts $f $report
close $f

if {![regexp -nocase {Design Nets Matched\s*\|\s*([0-9.]+)%\s*\(([0-9,]+)/([0-9,]+)\)} $report _ match_pct matched_nets total_nets]} {
    error "Missing matched SAIF nets in power.rpt"
}
if {![regexp {\|\s*Dynamic \(W\)\s*\|\s*([0-9.]+)} $report _ dyn_w]} {
    error "Missing Dynamic (W) in power.rpt"
}
regexp {\|\s*Device Static \(W\)\s*\|\s*([0-9.]+)} $report _ stat_w
regexp {\|\s*Total On-Chip Power \(W\)\s*\|\s*([0-9.]+)} $report _ total_w
regexp {\|\s*Confidence Level\s*\|\s*([A-Za-z]+)} $report _ confidence

# Also extract top-level module dynamic power (v3_gemm_core row) if present
set core_w $dyn_w
if {[regexp -line {^\s*\|\s*v3_gemm_core\s*\|\s*([0-9.]+)\s*\|} $report _ w_top]} {
    set core_w $w_top
}

regsub -all {,} $matched_nets "" matched_clean
regsub -all {,} $total_nets "" total_clean

set jf [open [file join $out_dir summary.json] w]
puts $jf [format "{
  \"core_dynamic_w\": %s,
  \"device_dynamic_w\": %s,
  \"device_static_w\": %s,
  \"total_on_chip_w\": %s,
  \"match_pct\": %s,
  \"matched_nets\": %s,
  \"total_nets\": %s,
  \"confidence\": \"%s\"
}" $core_w $dyn_w $stat_w $total_w $match_pct $matched_clean $total_clean $confidence]
close $jf
puts "V3_POWER_DONE core_w=$core_w match_pct=$match_pct"
