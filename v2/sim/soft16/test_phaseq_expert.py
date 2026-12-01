"""Regress the Phase Q capture-to-RTL layout and logical MAC accounting."""
import csv
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from measure import digest
from phaseq_expert import PROFILES, report_block, report_operator
from phaseq_vectors import OPERATORS, prepare
from run import matrix


class PhaseQTest(unittest.TestCase):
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

    def test_block_uses_head_count_and_logical_macs(self):
        operators = []
        for op in OPERATORS:
            attention = op in ('qk', 'pv')
            entry = dict(operator=op, m=9, k=3, n=5, rhs_bits=8 if attention else 4,
                         sample_lhs_skip=[0.25]*4, lhs_shape=[1, 4, 9, 3] if attention else [1, 9, 3])
            parts = [dict(profile=p, cycles=c, issues=8, drains=4) for p, c in zip(PROFILES, (40, 30, 20))]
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
