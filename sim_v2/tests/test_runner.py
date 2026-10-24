"""Guard against silent green regressions; these exercise the runner's acceptance gate."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from sim_v2.run import require_uvm_pass
from sim_v2.scripts.gen_quant_vectors import rational_quantize


class RunnerAcceptanceTests(unittest.TestCase):
    def test_no_summary_or_no_marker_does_not_pass(self):
        self.assertFalse(require_uvm_pass('SIM_V2_UVM_PASS'))
        self.assertFalse(require_uvm_pass('UVM_ERROR : 0\nUVM_FATAL : 0'))
        self.assertFalse(require_uvm_pass(''))

    def test_nonzero_error_never_passes(self):
        self.assertFalse(require_uvm_pass('SIM_V2_UVM_PASS\nUVM_ERROR : 1\nUVM_FATAL : 0'))
        self.assertFalse(require_uvm_pass('SIM_V2_UVM_PASS\nUVM_ERROR : 0\nUVM_FATAL : 1'))

    def test_later_summary_cannot_hide_an_earlier_error(self):
        self.assertFalse(require_uvm_pass('SIM_V2_UVM_PASS\nUVM_ERROR : 1\nUVM_FATAL : 0\nUVM_ERROR : 0\nUVM_FATAL : 0'))

    def test_questa_prefix_and_zero_summary(self):
        self.assertTrue(require_uvm_pass('# SIM_V2_UVM_PASS\n# UVM_ERROR : 0\n# UVM_FATAL : 0'))

    def test_model_pass_is_not_rtl_pass(self):
        log = 'SIM_V2_MODEL_PASS\nUVM_ERROR : 0\nUVM_FATAL : 0'
        self.assertTrue(require_uvm_pass(log, model_only=True))
        self.assertFalse(require_uvm_pass(log))

    def test_fraction_oracle_preserves_int64_extreme(self):
        self.assertEqual(rational_quantize(-(1 << 31), -(1 << 31), 31, 0), (-(1 << 63), -128, 1))
        self.assertEqual(rational_quantize(-257, 0, -1, 0), (-128, -128, 0))
        self.assertEqual(rational_quantize(255, 0, -1, 0), (128, 127, 1))

    def test_failed_rerun_cannot_reuse_stale_passed_receipts(self):
        root = Path(__file__).resolve().parents[2]
        with tempfile.TemporaryDirectory(prefix='sim-v2-receipts-') as directory:
            out = Path(directory)
            for name in ('models', 'dsp', 'quant_1'):
                (out / name).mkdir()
                (out / name / 'summary.json').write_text('{"status": "passed"}')
            run = subprocess.run(
                [sys.executable, str(root / 'sim_v2/scripts/regress.py'), '--suite', 'portable',
                 '--seeds', '1', '--p', '3', '--dry-run', '--output', str(out)],
                cwd=root, capture_output=True, text=True, timeout=30, check=False)
            report = json.loads((out / 'regression.json').read_text())
            self.assertNotEqual(run.returncode, 0)
            self.assertEqual(report['status'], 'failed')
            self.assertTrue(all(item['status'] == 'failed' for item in report['results']))


if __name__ == '__main__':
    unittest.main()
