"""Exercise Tcl control flow with explicit mocks; these are NOT Vivado results."""
import csv
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
HERE=ROOT/'dse/bg_pe'

MOCKS=r'''
proc version {args} { return mock-not-vivado }
proc create_project {args} {}
proc read_verilog {args} {}
proc read_xdc {args} {}
proc synth_design {args} {}
proc opt_design {args} {}
proc place_design {args} {}
proc phys_opt_design {args} {}
proc route_design {args} {}
proc close_project {args} {}
proc close_design {args} {}
proc open_checkpoint {args} {}
proc get_cells {args} {
    if {[string match *DSP48E1* $args]} {
        set cells {}; for {set i 0} {$i < $::expected} {incr i} { lappend cells dsp$i }; return $cells
    }
    return {cell0 cell1}
}
proc get_sites {args} { return {SLICE_X0Y0 SLICE_X0Y0 SLICE_X0Y1} }
proc all_registers {args} { return regs }
proc get_timing_paths {args} { return path0 }
proc get_property {args} { return 0.125 }
proc get_ports {args} { return ports }
proc get_filesets {args} { return fileset }
proc set_switching_activity {args} {}
proc make_report {args} {
    set idx [lsearch -exact $args -file]
    if {$idx >= 0} { set f [open [lindex $args [expr {$idx+1}]] w]; puts $f MOCK; close $f }
}
proc report_utilization {args} { make_report {*}$args }
proc report_timing_summary {args} { make_report {*}$args }
proc check_timing {args} { make_report {*}$args }
proc report_drc {args} { make_report {*}$args }
proc write_checkpoint {args} { set f [open [lindex $args end] w]; puts $f MOCK; close $f }
proc report_power {args} {
    set idx [lsearch -exact $args -file]
    set f [open [lindex $args [expr {$idx+1}]] w]
    puts $f {| Total On-Chip Power (W) | 0.114 |}
    puts $f {| Dynamic (W) | 0.014 |}
    puts $f {| Device Static (W) | 0.100 |}
    close $f
}
proc add_files {args} {}
proc set_property {args} {}
proc update_compile_order {args} {}
proc launch_simulation {args} {}
proc close_sim {args} {}
proc run {args} { if {[llength $args] != 2 || [lindex $args 1] ne "ns"} { error "bad simulation run" } }
proc open_saif {path} {set f [open $path w]; puts $f MOCK; close $f}
proc close_saif {args} {}
proc log_saif {args} {}
proc get_objects {args} {return objects}
proc read_saif {args} {
    set idx [lsearch -exact $args -out_file]
    set f [open [lindex $args [expr {$idx+1}]] w]; puts $f MOCK; close $f
}
'''


def tcl(script):
    result=subprocess.run(['tclsh'],input=MOCKS+'\n'+script,text=True,capture_output=True)
    # tclsh stdin can return 0 after a command error, so require an explicit sentinel.
    if result.returncode or 'SCRIPT_PASS' not in result.stdout:
        raise AssertionError(result.stdout+'\n'+result.stderr)
    return result


class TclFlows(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        subprocess.run([sys.executable,str(HERE/'generate.py')],check=True,capture_output=True)

    def test_dse_power_activity_pipeline_with_mocks(self):
        name='bg4_a2c2_p2'
        run_dir=HERE/'out/mock-part_5.0ns_route'/name
        script=f'''
set argv [list {{{HERE/'out/generated'}}} {name} 5.0 route mock-part]
source {{{HERE/'run_dse.tcl'}}}
set argv [list {{{run_dir}}}]
source {{{ROOT/'dse/dsp_packing/run_power.tcl'}}}
set argv [list {{{run_dir}}} {name} 50 75 w4 32]
source {{{HERE/'run_activity.tcl'}}}
puts SCRIPT_PASS
'''
        tcl(script)
        with (run_dir/'summary.csv').open() as f:
            rows=list(csv.DictReader(f))
        self.assertEqual([r['stage'] for r in rows],['synth','route'])
        self.assertEqual(rows[-1]['dsp48e1'],'1')
        self.assertEqual(rows[-1]['slice_sites'],'2')
        with (run_dir/'power_summary.csv').open() as f:
            q=next(csv.DictReader(f))
        self.assertEqual(q['dynamic_pj_per_product'],'17.5')
        with (run_dir/name/'activity_a50_w75_w4_n32/power_summary.csv').open() as f:
            q=next(csv.DictReader(f))
        self.assertEqual(q['activity_model'],'saif_synthetic_a50_w75_w4_n32_seed20261112')
        self.assertEqual(float(q['dynamic_pj_per_product']),17.5)
        result=subprocess.run([sys.executable,str(HERE/'report.py'),str(run_dir/'manifest.json'),
                               '--summary',str(run_dir/'summary.csv'),'--power',str(run_dir/'power_summary.csv'),
                               '--out',str(run_dir/'tables')],capture_output=True,text=True)
        self.assertEqual(result.returncode,0,result.stderr)
        with (run_dir/'tables/comparison.csv').open() as f:
            table=list(csv.DictReader(f))
        row=next(x for x in table if x['name']==name)
        # Baseline absent => no fabricated improvement.
        self.assertEqual(row['slice_reduction_pct'],'NA')
        self.assertEqual(row['status'],'MEASURED')

    def test_three_width_selections_and_complete_report(self):
        for selection in ('compare', 'compare_full', 'w8', 'w8_full'):
            run_dir=HERE/'out/mock-compare_5.0ns_route'/selection
            tcl(f"""
set argv [list {{{HERE/'out/generated'}}} {selection} 5.0 route mock-compare]
source {{{HERE/'run_dse.tcl'}}}
set argv [list {{{run_dir}}}]
source {{{ROOT/'dse/dsp_packing/run_power.tcl'}}}
puts SCRIPT_PASS
""")
            command=[sys.executable,str(HERE/'report.py'),str(run_dir/'manifest.json'),
                     '--summary',str(run_dir/'summary.csv'),'--power',str(run_dir/'power_summary.csv'),
                     '--cases-file',str(run_dir/'selected_cases.txt'), '--require-complete',
                     '--out',str(run_dir/'tables')]
            report=subprocess.run(command,capture_output=True,text=True)
            self.assertEqual(report.returncode,0,report.stderr)
            with (run_dir/'tables/horizontal.csv').open() as f:
                rows=list(csv.DictReader(f))
            expected=30 if selection.startswith('compare') else 13
            self.assertEqual(len(rows),expected)
            self.assertTrue(all(row['status']=='MEASURED' for row in rows))
            if selection.startswith('compare'):
                self.assertEqual({row['wb'] for row in rows},{'2','4','8'})
            # A missing power row must not be accepted as a complete campaign.
            power=run_dir/'power_summary.csv'
            lines=power.read_text().splitlines()
            power.write_text('\n'.join(lines[:-1])+'\n')
            report=subprocess.run(command,capture_output=True,text=True)
            self.assertNotEqual(report.returncode,0)

    def test_per_case_failure_is_recorded(self):
        name='bg2_a2c2_p2'
        run_dir=HERE/'out/mock-fail_5.0ns_route'/name
        tcl(f'''
rename synth_design original_synth_design
proc synth_design {{args}} {{ error "intentional mock synthesis failure" }}
set argv [list {{{HERE/'out/generated'}}} {name} 5.0 route mock-fail]
source {{{HERE/'run_dse.tcl'}}}
puts SCRIPT_PASS
''')
        self.assertIn(f'{name},FAIL',(run_dir/'failures.csv').read_text())
        self.assertIn('intentional mock',(run_dir/name/'failure.txt').read_text())


import sys
if __name__=='__main__':
    unittest.main()
