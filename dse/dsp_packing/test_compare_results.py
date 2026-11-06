"""Report regression tests. All files here are temporary synthetic fixtures."""
import csv
from pathlib import Path
import tempfile
import unittest

from compare_results import matrix_report


def row(name, throughput, dsp, slices, setup="1.0", period="5.0"):
    return dict(case=name, stage="route", part="xc7vx690tffg1761-2", period_ns=period,
                products_per_cycle=throughput, dsp48e1=dsp, lut_cells=100, ff_cells=100,
                carry4=10, srl_cells=0, setup_slack_ns=setup, hold_slack_ns="-0.389",
                slice_sites=slices)


class MatrixReportTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        self.addCleanup(self.directory.cleanup)

    def write(self, name, rows, legacy=False):
        path = self.root / name
        fields = list(rows[0])
        if legacy:
            fields.remove("slice_sites")
        with path.open("w", newline="") as stream:
            writer = csv.DictWriter(stream, fields, extrasaction="ignore")
            writer.writeheader()
            writer.writerows(rows)
        return path

    def test_selection_rounding_negative_reduce_and_timing_marker(self):
        path = self.write("summary.csv", [
            row("soft_6x2", 12, 0, 112), row("dual_3x2_add", 12, 2, 77),
            row("dual_3x2_sub", 12, 2, 86),
            row("overpack_6x2_fabric", 12, 1, 170),
            row("overpack_6x2_dsp_add", 12, 1, 175),
            row("soft_8x2", 16, 0, 143),
            row("overpack_8x2_dsp_add", 16, 1, 251, setup="-2.025"),
        ])
        text = matrix_report([path])
        self.assertIn("77 / **31.3%**", text)
        self.assertIn("170 / **-51.8%**", text)
        self.assertIn("251 / **-75.5%**†", text)
        self.assertIn("| 12/2×3 | dual_3x2_add | 2 | 77 |", text)
        self.assertIn("待测", text)
        self.assertIn("负 hold", text)

    def test_legacy_report_uses_slice_not_slice_lut(self):
        path = self.write("legacy.csv", [row("soft_2x2", 4, 0, "NA"),
                                        row("pack_2x2", 4, 1, "NA")], legacy=True)
        for name, slices in [("soft_2x2", "30"), ("pack_2x2", "20")]:
            report = self.root / name / "utilization_route.rpt"
            report.parent.mkdir()
            report.write_text(f"| Slice LUTs | 999 | 0 |\n| Slice | {slices} | 0 |\n")
        text = matrix_report([path])
        self.assertIn("| 4 乘积/拍 | 30 | 20 / **33.3%** |", text)

    def test_merge_disjoint_runs_and_keep_unmeasured_composition(self):
        baseline = self.write("baseline.csv", [row("soft_8x2", 16, 0, 143)])
        composition = self.write("new.csv", [row("dual_4x2_add", 16, 2, 150)])
        text = matrix_report([baseline, composition])
        self.assertIn("150 / **-4.9%**", text)
        self.assertIn("dual_4x2_add", text)
        self.assertIn("overpack_4x2_dsp_add", text.split("尚缺候选数据：")[1])
        with self.assertRaisesRegex(ValueError, "Missing measured Slice"):
            matrix_report([baseline, composition], require_complete=True)

    def test_reject_mixed_clock_period(self):
        path = self.write("mixed.csv", [row("soft_2x2", 4, 0, 30),
                                       row("pack_2x2", 4, 1, 20, period="10.0")])
        with self.assertRaisesRegex(ValueError, "Mixed parts or clock"):
            matrix_report([path])

    def test_reject_wrong_throughput_and_dsp_count(self):
        for bad in [row("dual_4x2_add", 8, 2, 150), row("dual_4x2_add", 16, 1, 150)]:
            with self.subTest(bad=bad):
                path = self.write("bad.csv", [row("soft_8x2", 16, 0, 143), bad])
                with self.assertRaisesRegex(ValueError, "Throughput or DSP mismatch"):
                    matrix_report([path])

    def test_reject_conflicting_measurements_and_synth_only(self):
        a = self.write("a.csv", [row("pack_2x2", 4, 1, 20)])
        b = self.write("b.csv", [row("pack_2x2", 4, 1, 21)])
        with self.assertRaisesRegex(ValueError, "Conflicting results"):
            matrix_report([a, b])
        r = row("pack_2x2", 4, 1, 20)
        r["stage"] = "synth"
        synth = self.write("synth.csv", [r])
        with self.assertRaisesRegex(ValueError, "No matrix route results"):
            matrix_report([synth])


if __name__ == "__main__":
    unittest.main()
