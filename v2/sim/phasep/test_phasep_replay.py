"""Exercise the packaged CLI on an independent, synthetic Phase P trace."""
import csv
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

import numpy as np


HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]


def archive(path, **arrays):
    np.savez(path, **arrays)
    return {"file": path.name, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}


def write_fixture(directory):
    # Output-major W4 rows [-8,7,-1], [2,0,-4], [3,1,-2] share byte boundaries.
    mask = np.zeros((3, 3), dtype=bool)
    mask[1, 1] = True
    static = archive(directory / "static.npz",
                     w4_packed=np.array([0x78, 0x2f, 0xc0, 0x13, 0x0e], np.uint8),
                     w_protected=mask, bias_i32=np.array([3, -2, 4], np.int32))
    raw = np.array([[[-128, 8, 0], [-1, -9, 64], [0, 2, 1]]], np.float32)
    a8 = raw.astype(np.int8)
    a8[..., 1] = 0
    # Hand-derived results include each integer bias once.
    normal = np.array([[[1027, -258, -380], [-53, -260, -127], [2, -6, 2]]], np.int32)
    call = archive(directory / "step_000.npz", raw_input=raw, a8=a8, normal_i32=normal,
                   a_protected=np.array([False, True, False]))
    manifest = {
        "schema_version": 1, "module_id": "expert.layers.0.mlp.gate_proj", "generation_id": 1,
        "steps_expected": 1, "static": dict(static, weight_shape=[3, 3]),
        "quantization": dict(method="outlier", outlier_ratio=0.01, a_interval=1., w_interval=1., o_interval=1.),
        "calls": [dict(call, flow_step=0, activation_shape=[1, 3, 3], raw_dtype="float32")],
    }
    (directory / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")


class ReplayTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.trace = self.root / "trace"
        self.trace.mkdir()
        write_fixture(self.trace)

    def run_cli(self, stage, *args):
        cmd = [sys.executable, str(HERE / "phasep_replay.pyz"), stage, "--repo", str(REPO),
               "--trace", str(self.trace), "--p", "2", "--c", "2", "--k-max", "3",
               "--out", str(self.root / stage), *args]
        return subprocess.run(cmd, cwd=self.root, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True)

    def result(self, stage, *args):
        process = self.run_cli(stage, *args)
        self.assertEqual(process.returncode, 0, process.stdout)
        return json.loads((self.root / stage / "summary.json").read_text())

    def test_survey_counts_shared_k_and_repeats_across_channel_tiles(self):
        summary = self.result("survey")
        # First two rows keep [1,1,1,2] K by plane, last row keeps [1,0,0,0].
        self.assertEqual(summary["predicted_sparse_issues"], 12)
        self.assertEqual(summary["dense_issues"], 48)

    def test_damaged_step_is_rejected(self):
        with (self.trace / "step_000.npz").open("ab") as handle:
            handle.write(b"changed after capture")
        result = self.run_cli("survey")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SHA-256 mismatch", result.stdout)
        self.assertFalse((self.root / "survey" / "summary.json").exists())

    @unittest.skipUnless(shutil.which("iverilog") and shutil.which("vvp"), "requires Icarus and vvp")
    def test_rtl_four_plane_reconstruction_with_bias_and_partial_tiles(self):
        summary = self.result("full", "--sim", "iverilog")
        self.assertEqual(summary["unique_outputs_checked_per_mode"], 9)
        self.assertEqual(summary["plane_commands_per_mode"], 16)
        for mode, issues in (("dense", 48), ("skip", 12)):
            self.assertEqual(summary["totals"][mode]["issued_groups"], issues)
            self.assertEqual(summary["totals"][mode]["output_beats"], 64)

    @unittest.skipUnless(shutil.which("iverilog") and shutil.which("vvp"), "requires Icarus and vvp")
    def test_resident_four_planes_load_and_drain_once(self):
        summary = self.result("full", "--sim", "iverilog", "--architecture", "row32",
                              "--c", "3", "--lanes", "2")
        self.assertEqual(summary["unique_outputs_checked_per_mode"], 9)
        self.assertEqual(summary["plane_commands_per_mode"], 8)
        self.assertEqual(summary["sram_loads_per_mode"], 2)
        self.assertEqual(summary["drains_per_mode"], 2)
        out = self.root / "full"
        # The last tile has one live token. Both groups start at the padded bottom
        # token, and the final group has only one valid channel. Check the raw handshakes.
        with (out / "sim/rtl_outputs.mem").open() as f:
            captured = [line.split() for line in f]
        coords_acc = [(int(r), int(c), int.from_bytes(bytes.fromhex(acc), "big", signed=True))
                      for r, c, acc, fp in captured]
        self.assertEqual(coords_acc, [(1, 0, 0), (1, 1, 0), (0, 0, -1), (0, 1, -4),
                                      (1, 2, 0), (0, 2, -2)])
        with (out / "rtl_cycles.csv").open() as f, (out / "rtl_plane_cycles.csv").open() as pf:
            tiles, planes = list(csv.DictReader(f)), list(csv.DictReader(pf))
        self.assertEqual(len(tiles), 4)
        self.assertEqual(len(planes), 16)
        self.assertNotIn("local_load_cycles", planes[0])
        self.assertNotIn("drain_cycles", planes[0])
        for mode, issues in (("dense", 24), ("skip", 6)):
            totals = summary["totals"][mode]
            self.assertEqual(totals["local_load_cycles"], 6)
            self.assertEqual(totals["issued_groups"], issues)
            self.assertEqual(totals["output_beats"], 8)
            self.assertEqual(totals["pe_group_shifts"], 8)
            self.assertEqual(totals["scale_loads"], 4)
            for field in ("issued_groups", "compute_cycles"):
                self.assertEqual(totals[field], sum(int(r[field]) for r in planes if r["mode"] == mode))
            for field in totals:
                self.assertEqual(totals[field], sum(int(r[field]) for r in tiles if r["mode"] == mode))


if __name__ == "__main__":
    unittest.main()
