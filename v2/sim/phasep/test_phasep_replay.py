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


def digit_magnitudes(a):
    # Divide the absolute integer into base-4 digits. For negatives use
    # residues 1..4 for the low digit; this independently models RTL +1.
    remaining = np.abs(np.asarray(a, dtype=np.int16))
    low = np.where(a < 0, (remaining - 1) % 4 + 1, remaining % 4)
    higher = (remaining - low) // 4
    return np.stack([low, higher % 4, (higher // 4) % 4, (higher // 16) % 4])


class InjectionTests(unittest.TestCase):
    def test_signed_groups_rounding_and_reproducibility(self):
        from bg_injection import inject_shared_bg

        # Include every A8 code, protected zeros, and fixed-width/full and tail token groups.
        rng = np.random.default_rng(27)
        a = np.stack([rng.permutation(np.arange(-128, 128)).astype(np.int8) for _ in range(8)])
        a[:, ::16] = 0
        for n, target in ((8, 0.), (8, .5), (2, .537), (1, 1.)):
            raw = a[:n].copy()
            untouched = raw.copy()
            old = digit_magnitudes(raw)
            old_zero = (old == 0).all(axis=1)
            modified, audit = inject_shared_bg(raw, target, 42, 3, 8)
            np.testing.assert_array_equal(raw, untouched)
            new = digit_magnitudes(modified)
            new_zero = (new == 0).all(axis=1)
            self.assertTrue(np.all((new == old) | (new == 0)))
            self.assertFalse(np.any(old_zero & ~new_zero))
            self.assertTrue(np.all(modified[:, ::16] == 0))
            self.assertEqual(modified.dtype, np.dtype(np.int8))
            self.assertEqual(audit["derived_a8_sha256"], hashlib.sha256(modified.tobytes()).hexdigest())
            want = max(int(old_zero.sum()), int(4*raw.shape[1]*target + .5))
            self.assertEqual(int(new_zero.sum()), want)
            self.assertEqual(audit["after_zero_groups_by_plane"], new_zero.sum(axis=1).tolist())
            self.assertEqual(audit["before_zero_groups_by_plane"], old_zero.sum(axis=1).tolist())
            self.assertEqual(audit["changed_elements"], np.count_nonzero(raw != modified))
            repeated, _ = inject_shared_bg(raw, target, 42, 3, 8)
            np.testing.assert_array_equal(modified, repeated)
            if target == 0.5:
                alternate, _ = inject_shared_bg(raw, target, 43, 3, 8)
                self.assertFalse(np.array_equal(modified, alternate))
            elif target == 0:
                np.testing.assert_array_equal(raw, modified)

        # The standard low magnitude digit for -4 would be zero. Hardware
        # keeps a low digit of 4 and three zero high digits: reaching 100%
        # requires clearing the final negative operand in the pack.
        negative = np.full((8, 9), -4, np.int8)
        unchanged, audit = inject_shared_bg(negative, .5, 1, 0, 0)
        np.testing.assert_array_equal(unchanged, negative)
        self.assertEqual(audit["before_zero_groups_by_plane"], [0, 9, 9, 9])
        clear, _ = inject_shared_bg(negative, 1., 1, 0, 0)
        self.assertFalse(np.any(clear))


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
        # Lane 0 drains channels 0 and 1; lane 1 owns only channel 2.
        # Each slot starts with the padded bottom token of the last tile.
        with (out / "sim/rtl_outputs.mem").open() as f:
            captured = [line.split() for line in f]
        coords_acc = [(int(r), int(c), int.from_bytes(bytes.fromhex(acc), "big", signed=True))
                      for r, c, acc, fp in captured]
        self.assertEqual(coords_acc, [(1, 0, 0), (1, 2, 0), (0, 0, -1), (0, 2, -2),
                                      (1, 1, 0), (0, 1, -4)])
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
        args = ("--sim", "iverilog", "--architecture", "row32", "--p", "4", "--c", "10",
                "--lanes", "4")
        # smoke deduplicates the first/last tile when the workload fits in one tile.
        stream = self.result("smoke", *args, "--schedule", "streaming", output="stream")
        serial = self.result("smoke", *args, "--schedule", "serialized", output="serial")
        self.assertEqual(stream["output_tiles"], 1)
        # Lane 3 owns only channel 9. Its slot 1 and 2 mask bits must both be clear.
        self.assertEqual(stream["channels_per_lane"], 3)
        slots = [(0, 3, 6, 9), (1, 4, 7), (2, 5, 8)]
        coords = [(0, row, channel) for beat in slots for row in (3, 2, 1, 0) for channel in beat]
        for mode in ("dense", "skip"):
            with (self.root / "stream/sim" / mode / "rtl_outputs.mem").open() as capture:
                self.assertEqual([tuple(map(int, line.split()[:3])) for line in capture], coords)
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

    def test_target_rejects_nonfinite_or_invalid_fraction(self):
        for value in ("nan", "inf", "-0.01", "1.01"):
            result = self.run_cli("survey", "--target-bg-sparsity", value)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse((self.root / "survey" / "summary.json").exists())

    def test_targeted_survey_still_checks_original_integer_oracle(self):
        # A correctly hashed but semantically corrupt trace must fail before
        # derived input gets a new golden matrix.
        with np.load(self.trace / "step_000.npz") as f:
            data = dict(f)
        data["normal_i32"][0, 0, 0] += 1
        descriptor = archive(self.trace / "step_000.npz", **data)
        manifest_path = self.trace / "manifest.json"
        manifest = json.loads(manifest_path.read_text())
        manifest["calls"][0].update(descriptor)
        manifest_path.write_text(json.dumps(manifest))
        result = self.run_cli("survey", "--target-bg-sparsity", ".5")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("integer replay", result.stdout)
        self.assertFalse((self.root / "survey" / "summary.json").exists())

    @unittest.skipUnless(shutil.which("iverilog") and shutil.which("vvp"), "requires Icarus and vvp")
    def test_targeted_replay_uses_derived_a8_and_original_weight(self):
        k, m, n = 24, 3, 3
        codes = np.array([-128, -86, -65, -4, 64, 85, 99, 127], np.int8)
        a = np.stack([np.resize(np.roll(codes, j), k) for j in range(m)])
        a[:, ::8] = 0
        w = np.resize(np.array([-8, 3, 5, 7, -1], np.int8), (n, k))
        w4 = w.ravel().astype(np.uint8) & 15
        bias = np.array([3, -2, 4], dtype=np.int32)
        static = archive(self.trace / "static.npz", w4_packed=w4[::2] | (w4[1::2] << 4),
                         w_protected=np.zeros((n, k), dtype=bool), bias_i32=bias)
        manifest_path = self.trace / "manifest.json"
        manifest = json.loads(manifest_path.read_text())
        manifest.update(static=dict(static, weight_shape=[n, k]), steps_expected=2, calls=[])
        for i, raw in enumerate([a, np.roll(a, 5, axis=1)]):
            normal = raw.astype(np.int32) @ w.astype(np.int32).T + bias
            call = archive(self.trace / f"step_{i:03d}.npz", raw_input=raw[None].astype(np.float32),
                           a8=raw[None], a_protected=np.zeros(k, bool), normal_i32=normal[None])
            manifest["calls"].append(dict(call, flow_step=i, activation_shape=[1, m, k], raw_dtype="float32"))
        manifest_path.write_text(json.dumps(manifest))
        original_files = {f.name: f.read_bytes() for f in self.trace.iterdir()}

        sim_args = ("--sim", "iverilog", "--lanes", "2", "--k-max", str(k))
        original = self.result("full", *sim_args, output="original")
        targeted = self.result("full", *sim_args, "--target-bg-sparsity", "0.5", "--seed", "42",
                               output="injected")
        self.assertEqual(original["input_variant"], "captured")
        self.assertEqual(original["reference_kind"], "captured_normal_i32")
        self.assertEqual(targeted["input_variant"], "synthetic_bg_zeroed")
        self.assertEqual(targeted["reference_kind"], "derived_a8_w4_plus_bias")
        self.assertLess(original["measured_skip_fraction"], .5)
        self.assertEqual(targeted["measured_skip_fraction"], .5)
        stats = targeted["bg_injection"]
        self.assertEqual(stats["target_skip_fraction"], .5)
        self.assertEqual(stats["seed"], 42)
        self.assertAlmostEqual(stats["native_skip_fraction"], original["measured_skip_fraction"])
        self.assertEqual(stats["achieved_skip_fraction"], targeted["measured_skip_fraction"])
        self.assertEqual(stats["issue_opportunities"], targeted["totals"]["dense"]["issued_groups"])
        with (self.root / "injected" / stats["audit_file"]).open() as f:
            by_group = json.load(f)["by_token_group"]
        self.assertEqual([(r["step"], r["m0"], r["n_tiles"]) for r in by_group],
                         [(s, m0, 2) for s in (0, 1) for m0 in (0, 2)])
        self.assertEqual(stats["changed_a8_elements"], sum(r["changed_elements"] for r in by_group))
        survey = self.result("survey", "--k-max", str(k), "--target-bg-sparsity", ".5", output="survey")
        for field in ("issue_opportunities", "native_zero_groups_by_plane", "derived_zero_groups_by_plane",
                      "native_skip_fraction", "achieved_skip_fraction", "changed_a8_elements"):
            self.assertEqual(stats[field], survey["bg_injection"][field])
        self.assertEqual(survey["predicted_sparse_issues"], targeted["totals"]["skip"]["issued_groups"])
        staged = self.root / "injected/sim"

        def sram_rows(directory, operand):
            words = (directory / f"{operand}.mem").read_text().split()
            return [words[i:i+k] for i in range(0, len(words), k)]

        orig_a = sram_rows(self.root / "original/sim", "act")
        inject_a = sram_rows(staged, "act")
        self.assertNotEqual(orig_a, inject_a)
        self.assertEqual(sram_rows(self.root / "original/sim", "weight"), sram_rows(staged, "weight"))
        expected = []
        for t, data in enumerate(inject_a):
            if t % 2:
                # The two N tiles share exactly one derived strip of activations.
                self.assertEqual(inject_a[t-1], data)
            words = np.array([int(x, 16) for x in data])
            vals = np.stack([words & 255, words >> 8]).astype(np.uint8).view(np.int8)
            if (t//2) % 2:
                self.assertFalse(np.any(vals[1]))  # M-tail's padded row
            zeros = (digit_magnitudes(vals) == 0).all(axis=1)
            self.assertEqual(int(zeros.sum()), 2*k)
            if t % 2 == 0:
                detail = by_group[t//2]
                self.assertEqual(zeros.sum(axis=1).tolist(), detail["after_zero_groups_by_plane"])
                valid = vals[:detail["valid_tokens"]]
                self.assertEqual(hashlib.sha256(valid.tobytes()).hexdigest(), detail["derived_a8_sha256"])
            weights = np.zeros((2, k), np.int32)
            start = (t % 2) * 2
            weights[:min(2, n-start)] = w[start:start+2]
            expected.append(vals.astype(np.int32) @ weights.T)

        for mode in ("dense", "skip"):
            with (staged / mode / "rtl_outputs.mem").open() as f:
                records = [line.split() for line in f]
            self.assertEqual(len(records), len(expected)*4)
            for t, row, col, acc, fp in records:
                value = int(expected[int(t)][int(row), int(col)])
                self.assertEqual(int(acc, 16), value & 0xffffffff)
                self.assertEqual(int(fp, 16), np.float32(value).view(np.uint32))

        # smoke evaluates only the first and last tiles of selected step 1.
        # It defaults to seed 42 and must stage the identical per-coordinate A8.
        self.result("smoke", *sim_args, "--target-bg-sparsity", ".5", "--steps", "1", output="subset")
        self.assertEqual(sram_rows(self.root / "subset/sim", "act"), [inject_a[4], inject_a[7]])
        self.result("smoke", *sim_args, "--target-bg-sparsity", ".5", "--steps", "1",
                    "--schedule", "serialized", output="serial")
        audit_name = "bg_injection_audit.json"
        self.assertEqual((self.root / "subset" / audit_name).read_bytes(),
                         (self.root / "serial" / audit_name).read_bytes())
        def counts(directory):
            with (self.root / directory / "rtl_plane_cycles.csv").open() as f:
                return [(r["m0"], r["n0"], r["plane"], r["mode"], r["issued_groups"]) for r in csv.DictReader(f)]
        self.assertEqual(counts("subset"), counts("serial"))
        self.assertEqual({f.name: f.read_bytes() for f in self.trace.iterdir()}, original_files)

    def test_streaming_requires_a_vector_output(self):
        run = self.run_cli("smoke", "--architecture", "scalar", "--schedule", "streaming")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("row32", run.stdout)
        self.assertFalse((self.root / "smoke" / "summary.json").exists())


if __name__ == "__main__":
    unittest.main()
