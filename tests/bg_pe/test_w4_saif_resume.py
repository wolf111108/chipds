"""Regression for resuming a Vivado 2018.3 SAIF run after the old port check."""
import csv
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parents[2] / "dse/bg_pe"
sys.path.insert(0, str(HERE))
from run_w4_saif import CASES

# Port activity is empty on 2018.3. Only connected nets carry SAIF markers.
VIVADO = r'''#!/usr/bin/tclsh
set script [lindex $argv [expr {[lsearch $argv -source]+1}]]
set argv [lrange $argv [expr {[lsearch $argv -tclargs]+1}] end]
proc unknown {cmd args} {return {}}
proc get_ports args {return ports}
proc get_nets {opt objects} {
    if {$opt ne "-of_objects" || $objects ne "ports"} {error "expected ports"}
    return nets
}
proc report_switching_activity args {
    if {[lindex $args end] ne "nets"} {return {}}
    set text "toggle rate = 12.5 ($::env(TEST_ACTIVITY_SOURCE))"
    if {[lindex $args 0] eq "-file"} {
        set f [open [lindex $args 1] w]; puts $f $text; close $f
    }
    return $text
}
proc launch_simulation args {puts SIMULATED}
proc open_saif path {set f [open $path w]; puts $f MOCK; close $f}
proc report_power args {
    set f [open [lindex $args end] w]
    puts $f {| Total On-Chip Power (W) | 1.750 |
| Dynamic (W) | 1.000 |
| Device Static (W) | 0.750 |}
    close $f
}
source $script
'''


class ResumeCampaign(unittest.TestCase):
    def test_legacy_soft_and_six_remaining(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            mock = root / "vivado"
            mock.write_text(VIVADO)
            mock.chmod(0o755)
            run = root / "compare"
            subprocess.run([sys.executable, HERE/"generate.py", "--out", run], check=True)
            specs = {s["name"]: s for s in json.loads((run/"manifest.json").read_text())["cases"]}
            rows = []
            for name in CASES:
                (run/name).mkdir()
                (run/name/"route.dcp").write_text("fixture")
                rows.append(dict(case=name, stage="route", part="xc7vx690tffg1761-2",
                                 period_ns="5.0", products_per_cycle=2048,
                                 dsp48e1=specs[name]["expected_dsp"], setup_slack_ns=0,
                                 hold_slack_ns=0, activity_model="vectorless", dynamic_w=1))
            for filename in ("summary.csv", "power_summary.csv"):
                with (run/filename).open("w") as f:
                    w = csv.DictWriter(f, fieldnames=list(rows[0]))
                    w.writeheader()
                    w.writerows(rows)
            cmd = [sys.executable, HERE/"run_w4_saif.py"]
            subprocess.run(cmd+[run, "--prepare-only", "--samples", "16"], check=True)
            campaign, = run.glob("saif_w4_p8_*")
            soft = campaign/CASES[0]
            report = soft/"power_saif.rpt"
            report.write_text("| Total On-Chip Power (W) | 2.500 |\n| Dynamic (W) | 1.790 |\n"
                              "| Device Static (W) | 0.710 |\n")
            (soft/"activity.saif").write_text("mock existing SAIF")
            resume = cmd+["--resume", campaign]
            env = dict(os.environ, PATH=str(root)+os.pathsep+os.environ["PATH"],
                       TEST_ACTIVITY_SOURCE="D")
            self.assertNotEqual(subprocess.run(resume, env=env, capture_output=True).returncode, 0)
            env["TEST_ACTIVITY_SOURCE"] = "S"
            subprocess.run(resume, env=env, check=True)
            with (campaign/"comparison.csv").open() as f:
                results = list(csv.DictReader(f))
            self.assertEqual([r["case"] for r in results], CASES)
            self.assertEqual(results[0]["dynamic_w"], "1.790")
            for name in CASES:
                log = (campaign/name/"vivado.resume.log.txt").read_text()
                self.assertEqual("SIMULATED" in log, name != CASES[0])
                self.assertIn("(S)", (campaign/name/"input_activity.rpt").read_text())


if __name__ == "__main__":
    unittest.main()
