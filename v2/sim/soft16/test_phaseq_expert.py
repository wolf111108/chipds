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
            groups = prepare(root, root/'vectors', entry)
            self.assertEqual([(g['k'], g['tiles'], g['reuse_tiles']) for g in groups], [(768, 8, 2), (1, 8, 2)])
            for g in groups:
                width = g['k']
                part = root/'vectors'/f'k{width}'
                with (part/'act.mem').open() as af, (part/'weight.mem').open() as wf, \
                        (part/'resident_w.mem').open() as rf, (part/'tiles.csv').open() as coords:
                    for tile in csv.DictReader(coords):
                        mo, ko, no = (int(tile[key]) for key in ('m0', 'k0', 'n0'))
                        lhs = a[mo:mo+8, ko:ko+width]
                        rhs = b[ko:ko+width, no:no+256]
                        left = matrix(af, width, 8, 8)
                        right = matrix(wf, width, 256, 4)
                        expected = (rhs & 15)-8 if tile['rhs_pass'] == 'low' else rhs >> 4
                        np.testing.assert_array_equal(left, np.pad(lhs.T, ((0, 0), (0, 8-len(lhs)))))
                        np.testing.assert_array_equal(right, np.pad(expected, ((0, 0), (0, 256-rhs.shape[1]))))
                        if mo == 0:
                            np.testing.assert_array_equal(matrix(rf, width, 256, 4), right)
                    self.assertEqual(rf.read(), '')

    def test_block_uses_head_count_and_logical_macs(self):
        operators = []
        for op in OPERATORS:
            attention = op in ('qk', 'pv')
            entry = dict(operator=op, m=9, k=3, n=5, rhs_bits=8 if attention else 4,
                         sample_lhs_skip=[0.25]*4, lhs_shape=[1, 4, 9, 3] if attention else [1, 9, 3])
            parts = [dict(profile=p, cycles=c) for p, c in zip(PROFILES, (40, 30, 20))]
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
