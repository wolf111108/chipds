"""Exercise the packaged CLI on an independent, synthetic Phase P trace."""
import csv
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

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

    def run_cli(self, stage, *args, output=None):
        cmd = [sys.executable, str(HERE / "phasep_replay.pyz"), stage, "--repo", str(REPO),
               "--trace", str(self.trace), "--p", "2", "--c", "2", "--k-max", "3",
               "--out", str(self.root / (output or stage)), *args]
        return subprocess.run(cmd, cwd=self.root, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True)

    def result(self, stage, *args, output=None):
        process = self.run_cli(stage, *args, output=output)
        self.assertEqual(process.returncode, 0, process.stdout)
        return json.loads((self.root / (output or stage) / "summary.json").read_text())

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
        summary = self.result("full", "--sim", "iverilog", "--architecture", "scalar")
        self.assertEqual(summary["unique_outputs_checked_per_mode"], 9)
        self.assertEqual(summary["plane_commands_per_mode"], 16)
        for mode, issues in (("dense", 48), ("skip", 12)):
            self.assertEqual(summary["totals"][mode]["issued_groups"], issues)
            self.assertEqual(summary["totals"][mode]["output_beats"], 64)

    @unittest.skipUnless(shutil.which("iverilog") and shutil.which("vvp"), "requires Icarus and vvp")
    def test_resident_four_planes_load_and_drain_once(self):
        summary = self.result("full", "--sim", "iverilog", "--architecture", "row32",
                              "--c", "3", "--lanes", "2", "--schedule", "serialized")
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

    def add_zero_step(self):
        # A second invocation with different data catches stale SRAM and ACC
        # reuse at step boundaries. Its integer output still includes the bias.
        raw = np.zeros((1, 3, 3), dtype=np.float32)
        normal = np.tile(np.array([3, -2, 4], dtype=np.int32), (1, 3, 1))
        entry = archive(self.trace / "step_001.npz", raw_input=raw, a8=raw.astype(np.int8),
                        normal_i32=normal, a_protected=np.zeros(3, dtype=bool))
        manifest_file = self.trace / "manifest.json"
        manifest = json.loads(manifest_file.read_text())
        manifest["steps_expected"] = 2
        manifest["calls"].append(dict(entry, flow_step=1, activation_shape=[1, 3, 3],
                                      raw_dtype="float32"))
        manifest_file.write_text(json.dumps(manifest), encoding="utf-8")

    @unittest.skipUnless(shutil.which("iverilog") and shutil.which("vvp"), "requires Icarus and vvp")
    def test_stream_ping_pong_across_tiles_and_steps(self):
        self.add_zero_step()
        common = ("--sim", "iverilog", "--lanes", "2", "--k-max", "5")
        serial = self.result("full", *common, "--schedule", "serialized", output="serial")
        # Count real simulator launches independently of the reported schedule.
        # This regression would catch a runner that reopened vvp per tile or step.
        launch_log = self.root / "vvp.log"
        vvp_wrapper = self.root / "vvp"
        vvp_wrapper.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$PHASEP_VVP_LOG"\n'
                               'exec "$PHASEP_REAL_VVP" "$@"\n')
        vvp_wrapper.chmod(0o755)
        environment = dict(PATH=str(self.root) + os.pathsep + os.environ["PATH"],
                           PHASEP_REAL_VVP=shutil.which("vvp"), PHASEP_VVP_LOG=str(launch_log))
        with patch.dict(os.environ, environment):
            stream = self.result("full", *common, output="stream")
        launches = launch_log.read_text().splitlines()
        self.assertEqual(len(launches), 2)
        self.assertTrue(all("+tiles=8" in line.split() for line in launches))
        self.assertTrue(any("+skip=0" in line.split() for line in launches))
        self.assertTrue(any("+skip=1" in line.split() for line in launches))
        self.assertEqual(stream["architecture"], "row32")
        self.assertEqual(stream["schedule"], "streaming")
        self.assertEqual(stream["simulator_runs_per_mode"], 1)
        self.assertEqual(serial["simulator_runs_per_mode"], 8)
        self.assertEqual(stream["streaming_core_speedup"],
                         stream["totals"]["dense"]["end_to_end_cycles"] /
                         stream["totals"]["skip"]["end_to_end_cycles"])
        self.assertEqual(stream["unique_outputs_checked_per_mode"], 18)
        # Four output tiles per step. Both dimensions require padding.
        self.assertEqual(stream["output_tiles"], 8)
        self.assertEqual(stream["plane_commands_per_mode"], 32)
        with (self.root / "stream/rtl_cycles.csv").open() as f:
            tiles = list(csv.DictReader(f))
        with (self.root / "stream/rtl_plane_cycles.csv").open() as f:
            planes = list(csv.DictReader(f))
        with (self.root / "serial/rtl_plane_cycles.csv").open() as f:
            old_planes = list(csv.DictReader(f))

        def command_key(row):
            return tuple(row[key] for key in ("step", "m0", "n0", "mode", "plane"))

        def command_counts(rows):
            return {command_key(row): (int(row["issued_groups"]), int(row["compute_cycles"]))
                    for row in rows}

        self.assertEqual(len(tiles), 16)
        self.assertEqual(len(planes), 64)
        self.assertEqual(command_counts(planes), command_counts(old_planes))
        for mode, issues in (("dense", 96), ("skip", 12)):
            with self.subTest(mode=mode):
                self.assertEqual(stream["totals"][mode]["issued_groups"], issues)
                self.assertEqual(stream["totals"][mode]["local_load_cycles"], 8*3)
                actual = [r for r in tiles if r["mode"] == mode]
                self.assertEqual([(int(r["step"]), int(r["m0"]), int(r["n0"])) for r in actual],
                                 [(step, m, n) for step in (0, 1) for m in (0, 2) for n in (0, 2)])
                self.assertEqual([int(r["bank"]) for r in actual], [0, 1]*4)
                self.assertEqual([int(r["tile_id"]) for r in actual], list(range(8)))
                compute_edges = set()
                for r in planes:
                    if r["mode"] == mode:
                        start, done = int(r["compute_start"]), int(r["compute_done"])
                        self.assertEqual(done-start, int(r["compute_cycles"]))
                        compute_edges.update(range(start, done))
                drain_edges = {cycle for r in actual
                               for cycle in range(int(r["drain_start"]), int(r["drain_done"]))}
                saved = 0
                for i, r in enumerate(actual):
                    first, last = int(r["load_start"]), int(r["load_end"])
                    writes = set(range(first, last+1))
                    self.assertEqual(len(writes), 3)
                    self.assertLess(last, int(r["compute_start"]))
                    if i >= 2:
                        self.assertGreaterEqual(first, int(actual[i-2]["compute_done"]))
                    compute_overlap = len(writes & compute_edges)
                    drain_overlap = len(writes & drain_edges)
                    self.assertEqual(int(r["load_compute_overlap_cycles"]), compute_overlap)
                    self.assertEqual(int(r["load_drain_overlap_cycles"]), drain_overlap)
                    self.assertEqual(int(r["load_unoverlapped_cycles"]),
                                     len(writes - (compute_edges | drain_edges)))
                    self.assertEqual(int(r["end_to_end_cycles"]), int(r["drain_done"]) -
                                     (int(actual[i-1]["drain_done"]) if i else first - 1))
                    saved += compute_overlap
                self.assertEqual(int(actual[0]["load_unoverlapped_cycles"]), 3)
                self.assertGreater(saved, 0)
                elapsed = int(actual[-1]["drain_done"]) - int(actual[0]["load_start"]) + 1
                self.assertEqual(stream["totals"][mode]["end_to_end_cycles"], elapsed)
                self.assertLess(elapsed, serial["totals"][mode]["end_to_end_cycles"])
                # The first stage writes 3 K rows per tile even when K_MAX=5.
                # Check every accepted physical coordinate/ACC; only valid trace
                # positions are cropped by the higher-level normal_i32 oracle.
                raw_acc = np.array([[1024, -256, -384], [-56, -258, -131], [-1, -4, -2]])
                raw = self.root / "stream/sim" / mode / "rtl_outputs.mem"
                with raw.open() as f:
                    capture = [line.split() for line in f]
                self.assertEqual(len(capture), len(actual)*4)
                for beat, words in enumerate(capture):
                    tile_id, row, col = map(int, words[:3])
                    self.assertEqual((tile_id, row, col), (beat//4, 1-(beat//2)%2, beat%2))
                    r = actual[tile_id]
                    m, n = int(r["m0"])+row, int(r["n0"])+col
                    acc = int(raw_acc[m, n]) if r["step"] == "0" and m < 3 and n < 3 else 0
                    self.assertEqual(int(words[3], 16), acc & 0xffffffff)
                    self.assertEqual(int(words[4], 16), np.float32(acc).view(np.uint32))

    @unittest.skipUnless(shutil.which("iverilog") and shutil.which("vvp"), "requires Icarus and vvp")
    def test_single_tile_counts_both_cold_load_and_final_drain(self):
        args = ("--sim", "iverilog", "--architecture", "row32", "--p", "4", "--c", "4",
                "--lanes", "2")
        # smoke deduplicates the first/last tile when the workload fits in one tile.
        stream = self.result("smoke", *args, "--schedule", "streaming", output="stream")
        serial = self.result("smoke", *args, "--schedule", "serialized", output="serial")
        self.assertEqual(stream["output_tiles"], 1)
        for mode in ("dense", "skip"):
            measured = stream["totals"][mode]
            self.assertEqual(measured["end_to_end_cycles"], serial["totals"][mode]["end_to_end_cycles"])
            self.assertEqual(measured["load_compute_overlap_cycles"], 0)
            self.assertEqual(measured["load_drain_overlap_cycles"], 0)
            self.assertEqual(measured["load_unoverlapped_cycles"], 3)
            self.assertGreater(measured["drain_cycles"], 0)

    @unittest.skipUnless(shutil.which("iverilog") and shutil.which("vvp"), "requires Icarus and vvp")
    def test_sparse_compute_can_finish_before_prefetch(self):
        # All windows are skipped. Here the next SRAM write stream is longer
        # than the compute/drain it can overlap, so the next command must wait.
        k = 128
        raw = np.zeros((1, 3, k), np.float32)
        manifest_file = self.trace / "manifest.json"
        manifest = json.loads(manifest_file.read_text())
        manifest["static"] = dict(archive(self.trace / "static.npz",
                                          w4_packed=np.zeros(3*k//2, np.uint8),
                                          w_protected=np.zeros((3, k), np.bool_)), weight_shape=[3, k])
        call = archive(self.trace / "step_000.npz", raw_input=raw, a8=raw.astype(np.int8),
                       normal_i32=np.zeros((1, 3, 3), np.int32), a_protected=np.zeros(k, np.bool_))
        manifest["calls"] = [dict(call, flow_step=0, activation_shape=list(raw.shape), raw_dtype="float32")]
        manifest_file.write_text(json.dumps(manifest))
        summary = self.result("full", "--sim", "iverilog", "--architecture", "row32",
                              "--lanes", "2", "--k-max", str(k))
        self.assertEqual(summary["totals"]["skip"]["issued_groups"], 0)
        with (self.root / "full/rtl_cycles.csv").open() as f:
            rows = [r for r in csv.DictReader(f) if r["mode"] == "skip"]
        self.assertGreater(int(rows[1]["load_unoverlapped_cycles"]), 0)
        self.assertGreater(int(rows[1]["load_end"]), int(rows[0]["drain_done"]))
        self.assertGreater(int(rows[1]["compute_start"]), int(rows[1]["load_end"]))
        self.assertEqual(summary["totals"]["skip"]["local_load_cycles"], len(rows)*k)

    def test_streaming_requires_a_vector_output(self):
        run = self.run_cli("smoke", "--architecture", "scalar", "--schedule", "streaming")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("row32", run.stdout)
        self.assertFalse((self.root / "smoke" / "summary.json").exists())


if __name__ == "__main__":
    unittest.main()
