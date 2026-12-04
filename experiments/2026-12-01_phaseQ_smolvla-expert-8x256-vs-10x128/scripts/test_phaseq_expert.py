"""Regress the Phase Q capture-to-RTL layout and logical MAC accounting."""
import csv
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

import numpy as np

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
sys.path.insert(0, str(SCRIPT_DIR))
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from phaseq_expert import PROFILES, compare_arrays, report_block, report_linear, report_operator
from replay_lib import digest, save_csv
from run import matrix
from vectors import LINEAR_GROUPS, LINEARS, OPERATORS, fused_entry, prepare, read_manifest


class PhaseQTest(unittest.TestCase):
    def test_fused_channels_cross_a_tile_and_split_to_capture_outputs(self):
        # One nonzero digit in each of two M tiles. The other six tail rows are padding.
        a = np.zeros((10, 3), np.int8)
        a[0, 0] = 1
        a[-1, 2] = 1
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            members = []
            weights = []
            for i, (name, n) in enumerate(zip(('q_proj', 'k_proj', 'v_proj'), (253, 7, 2))):
                w = (np.arange(3*n).reshape(3, n) % 16 - 8).astype(np.int8)
                bias = np.arange(n, dtype=np.int32) + 37*i
                normal = a.astype(np.int32) @ w + bias
                path = root/(name+'.npz')
                np.savez(path, a_mk=a, b_kn=w, bias_i32=bias, normal_i32=normal, rhs_bits=4)
                members.append(dict(operator=name, file=path.name, sha256=digest(path), m=10, k=3, n=n,
                                    lhs_shape=[1, 10, 3], rhs_bits=4, sample_lhs_skip=[2/3, 1, 1, 1]))
                weights.append(w)
            entry = fused_entry('qkv_proj', members)
            group, = prepare(root, root/'fused', entry, members=members)
            self.assertEqual(group['tiles'], 4)
            self.assertEqual(group['skip_issues'], 4)
            self.assertEqual(group['skip_mapped_slots'], 10*262)
            self.assertEqual(group['dense_mapped_slots'], 4*3*10*262)
            with (root/'fused/k3/resident_w.mem').open() as f:
                decoded = np.concatenate([matrix(f, 3, 256, 4) for _ in range(2)], axis=1)
            np.testing.assert_array_equal(decoded[:, :262], np.concatenate(weights, axis=1))
            self.assertFalse(decoded[:, 262:].any())

            np.savez(path, a_mk=a, b_kn=w, bias_i32=bias, normal_i32=normal+1, rhs_bits=4)
            members[-1]['sha256'] = digest(path)
            with self.assertRaisesRegex(AssertionError, 'v_proj'):
                prepare(root, root/'wrong-output', entry, members=members)

            # Equal shape and BG rates do not establish that two quantized tensors match.
            changed = a.copy()
            changed[0, 0] = 2
            np.savez(path, a_mk=changed, b_kn=w, bias_i32=bias, normal_i32=normal, rhs_bits=4)
            members[-1]['sha256'] = digest(path)
            with self.assertRaisesRegex(ValueError, 'quantized IA differs at v_proj'):
                prepare(root, root/'bad', entry, members=members)

    def test_linear_manifest_does_not_require_attention(self):
        entries = [dict(operator=name, flow_step=0, generation_id=6) for name in LINEARS]
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root/'manifest.json').write_text(json.dumps(dict(component='expert', sample_batch=0, sample_head=0,
                                                              operators=entries)))
            _, records = read_manifest(root, LINEARS)
            self.assertEqual(set(records), set(LINEARS))

    def test_linear_report_counts_each_logical_projection_once(self):
        records = {op: dict(m=9, k=3, n=i+1) for i, op in enumerate(LINEARS)}
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            for layout, groups in [('fused', LINEAR_GROUPS), ('separate', {op: (op,) for op in LINEARS})]:
                rows = [dict(operator=name, profile=profile, op_cycles=20, sample_issues=10,
                             sample_drains=4, sample_mapped_slots=120,
                             logical_macs=sum(27*records[op]['n'] for op in members))
                        for name, members in groups.items() for profile in PROFILES]
                report_linear(out, rows, 6, 16, layout, records)
                with (out/'linear.csv').open() as f:
                    for row in csv.DictReader(f):
                        self.assertEqual(int(row['logical_macs']), 9*3*28)
                        self.assertEqual(int(row['cycles']), len(groups)*20)
                        self.assertEqual(float(row['issue_rate_pct']), 50.0)
                        self.assertAlmostEqual(float(row['gops']), 2*9*3*28/(5*len(groups)*20))

    def test_split_signed_w8_streams_and_padding(self):
        m, k, n = 9, 769, 257
        a = np.zeros((m, k), np.int8)
        a[0, ::2], a[-1, -1] = 1, -128
        b = np.random.default_rng(19).integers(-128, 128, (k, n), dtype=np.int8)
        bias = np.arange(n, dtype=np.int32) - 9
        normal = a.astype(np.int32) @ b.astype(np.int32) + bias
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            src = root/'qk.npz'
            np.savez(src, a_mk=a, b_kn=b, bias_i32=bias, normal_i32=normal, rhs_bits=8)
            entry = dict(operator='qk', file=src.name, sha256=digest(src), rhs_bits=8, m=m, k=k, n=n,
                         sample_lhs_skip=[1-count/(2*k) for count in (386, 1, 1, 1)])
            for op, paired, tiles in [('qk', False, 8), ('pv', True, 6)]:
                with self.subTest(op=op):
                    entry['operator'] = op
                    destination = root/op
                    groups = prepare(root, destination, entry, paired=paired)
                    self.assertEqual([(g['k'], g['tiles'], g['reuse_tiles']) for g in groups],
                                     [(768, tiles, 2), (1, tiles, 2)])
                    for group in groups:
                        width = group['k']
                        part = destination/f'k{width}'
                        with (part/'act.mem').open() as af, (part/'weight.mem').open() as wf, \
                                (part/'resident_w.mem').open() as rf, (part/'tiles.csv').open() as coords:
                            for tile in csv.DictReader(coords):
                                mo, ko, no = (int(tile[key]) for key in ('m0', 'k0', 'n0'))
                                lhs = a[mo:mo+8, ko:ko+width]
                                cols = 128 if paired else 256
                                rhs = b[ko:ko+width, no:no+cols]
                                self.assertEqual(int(tile['valid_n']), rhs.shape[1])
                                left = matrix(af, width, 8, 8)
                                right = matrix(wf, width, 256, 4)
                                low, high = (rhs & 15)-8, rhs >> 4
                                if paired:
                                    self.assertEqual(tile['rhs_pass'], 'low_high')
                                    expected = np.concatenate((low, high), axis=1)
                                else:
                                    expected = low if tile['rhs_pass'] == 'low' else high
                                np.testing.assert_array_equal(left, np.pad(lhs.T, ((0, 0), (0, 8-len(lhs)))))
                                np.testing.assert_array_equal(right, np.pad(expected, ((0, 0), (0, 256-expected.shape[1]))))
                                if mo == 0:
                                    np.testing.assert_array_equal(matrix(rf, width, 256, 4), right)
                            self.assertEqual(rf.read(), '')

    def test_pv_64_columns_share_each_issue_and_drain(self):
        m, k, n = 50, 227, 64
        a = np.ones((m, k), dtype=np.int8)
        a[:, 1::2] = 0
        b = np.arange(k*n, dtype=np.int32).astype(np.int8).reshape(k, n)
        bias = np.arange(n, dtype=np.int32)
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            src = root/'pv.npz'
            np.savez(src, a_mk=a, b_kn=b, bias_i32=bias, normal_i32=a.astype(np.int32) @ b + bias, rhs_bits=8)
            entry = dict(operator='pv', file=src.name, sha256=digest(src), rhs_bits=8, m=m, k=k, n=n,
                         sample_lhs_skip=[113/227, 1, 1, 1])
            serial, = prepare(root, root/'serial', entry)
            paired, = prepare(root, root/'paired', entry, paired=True)
            self.assertEqual((serial['tiles'], paired['tiles']), (14, 7))
            self.assertEqual((serial['dense_issues'], paired['dense_issues']), (12712, 6356))
            self.assertEqual(paired['skip_issues'], 7*114)
            self.assertEqual(serial['skip_issues'], 2*paired['skip_issues'])
            self.assertEqual((serial['reuse_tiles'], paired['reuse_tiles']), (7, 7))
            # One M group consumes two physical W streams in serial, one in paired.
            for field in ('act.mem', 'weight.mem', 'resident_w.mem', 'plane.mem'):
                self.assertEqual((root/'serial/k227'/field).stat().st_size,
                                 2*(root/'paired/k227'/field).stat().st_size)

    def test_array_comparison_checks_workload_and_profiles(self):
        profiles = list(PROFILES[1:])
        common = dict(manifest_sha256='example', captured_block=6, input_kind='capture', input_gbps=16,
                      clock_ns=5, sim='vcs', drain_lanes=64, linear_layout='fused', pv_layout='paired',
                      attention_method='head0_rtl_times_manifest_heads', profiles=profiles)
        with TemporaryDirectory() as tmp:
            out = Path(tmp)
            for p, c, cycles in [(8, 256, 60), (10, 128, 40)]:
                directory = out/f'{p}x{c}'
                directory.mkdir()
                workload = dict(common, array_rows=p, array_cols=c)
                (directory/'workload.json').write_text(json.dumps(workload))
                reports = [dict(profile=profile, block_macs=600, block_cycles=cycles,
                                block_latency_ms=cycles*5e-6, gops=1200/(cycles*5)) for profile in profiles]
                save_csv(directory/'block.csv', reports)
            compare_arrays(out)
            with (out/'comparison.csv').open() as f:
                rows = list(csv.DictReader(f))
            self.assertEqual([row['profile'] for row in rows], profiles)
            self.assertEqual(float(rows[0]['speedup_10x128_vs_8x256']), 1.5)
            (directory/'workload.json').write_text(json.dumps(dict(workload, input_gbps=32)))
            with self.assertRaisesRegex(ValueError, 'input_gbps'):
                compare_arrays(out)
            (directory/'workload.json').write_text(json.dumps(workload))
            save_csv(directory/'block.csv', reports[:1])
            with self.assertRaisesRegex(ValueError, 'incomplete'):
                compare_arrays(out)
            reports[0]['block_macs'] += 1
            save_csv(directory/'block.csv', reports)
            with self.assertRaisesRegex(ValueError, 'MAC counts'):
                compare_arrays(out)

    def test_fused_block_single_profile_uses_shape_and_head_multiplicity(self):
        rows = []
        profile = PROFILES[2]
        for op in (*LINEAR_GROUPS, 'qk', 'pv'):
            attention = op in ('qk', 'pv')
            entry = dict(operator=op, m=10, k=2, n=10, rhs_bits=8 if attention else 4,
                         sample_lhs_skip=[0.75]*4, episode_lhs_skip=[0.8]*4,
                         lhs_shape=[1, 15, 10, 2] if attention else [1, 10, 2])
            sample = dict(profile=profile, cycles=30, issues=6, drains=4, mapped_slots=300,
                          skip_issues=6, dense_issues=8)
            result, = report_operator(entry, [sample], 'paired' if op == 'pv' else 'serial',
                                      p=10, c=128, profiles=(profile,))
            self.assertEqual(result['sample_bg_skip_pct'], 25)
            self.assertEqual(result['capture_p8_sample_bg_skip_pct'], 75)
            self.assertIsNone(result['layer_episode_bg_skip_pct'])
            self.assertIsNone(result['speedup_vs_dense'])
            rows.append(result)
        with TemporaryDirectory() as tmp:
            path = Path(tmp)
            report_block(path, rows, 6, 16, fused=True, p=10, c=128, profiles=(profile,))
            with (path/'block.csv').open() as f:
                row, = csv.DictReader(f)
        calls = 4 + 2*15
        self.assertEqual(int(row['block_cycles']), calls*30)
        self.assertEqual(int(row['block_macs']), calls*200)
        self.assertEqual(int(row['issues']), calls*6)
        self.assertAlmostEqual(float(row['mapped_pe_util_pct']), 100*300/(30*10*128))
        self.assertEqual(row['speedup_vs_dense'], '')

    def test_block_uses_head_count_and_logical_macs(self):
        operators = []
        for op in OPERATORS:
            attention = op in ('qk', 'pv')
            entry = dict(operator=op, m=9, k=3, n=5, rhs_bits=8 if attention else 4,
                         sample_lhs_skip=[0.25]*4, lhs_shape=[1, 4, 9, 3] if attention else [1, 9, 3])
            parts = [dict(profile=p, cycles=c, issues=8, drains=4, mapped_slots=90, dense_issues=12, skip_issues=8)
                     for p, c in zip(PROFILES, (40, 30, 20))]
            operators.extend(report_operator(entry, parts))
        with TemporaryDirectory() as tmp:
            report_block(Path(tmp), operators, 6, 16)
            with (Path(tmp)/'block.csv').open() as f:
                results = list(csv.DictReader(f))
        # Seven single linear calls and two four-head attention calls per block.
        for row, cycles in zip(results, (600, 450, 300)):
            self.assertEqual(int(row['block_macs']), 2025)
            self.assertEqual(int(row['block_cycles']), cycles)
            self.assertAlmostEqual(float(row['gmac_s']), 2025/(5*cycles))
            self.assertEqual(int(row['estimated_diffusion_gemm_cycles']), 160*cycles)
            self.assertAlmostEqual(float(row['speedup_vs_dense']), 600/cycles)


if __name__ == '__main__':
    unittest.main()
