"""Round trip a 10-row signed, partial-column PV through the plane scoreboard."""
import csv
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from measure import digest
from phaseq_vectors import pack_skip_rates, prepare
from run import matrix


class GeometryTest(unittest.TestCase):
    def test_regroup_capture_and_decode_last_rows_and_paired_tail(self):
        a = np.zeros((11, 3), np.int8)
        a[7, 0], a[8, 0], a[9, 1], a[10, 2] = 1, 1, -1, -128
        # P8 spreads the two first-plane hits at K=0 across two different packs.
        np.testing.assert_allclose(pack_skip_rates(a, 8), [2/6, 5/6, 5/6, 5/6])
        np.testing.assert_allclose(pack_skip_rates(a, 10), [3/6, 5/6, 5/6, 5/6])
        b = np.arange(3*65).astype(np.int8).reshape(3, 65)
        bias = np.arange(65, dtype=np.int32)
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / 'pv.npz'
            np.savez(path, a_mk=a, b_kn=b, rhs_bits=8, bias_i32=bias,
                     normal_i32=a.astype(np.int32) @ b + bias)
            entry = dict(operator='pv', m=11, k=3, n=65, rhs_bits=8,
                         file=path.name, sha256=digest(path), sample_lhs_skip=pack_skip_rates(a, 8))
            group, = prepare(root, root/'pv', entry, paired=True, p=10, c=128)
            self.assertEqual((group['tiles'], group['reuse_tiles'], group['skip_issues']), (4, 2, 12))
            run = root/'pv/k3'
            with (run/'tiles.csv').open() as f:
                coords = list(csv.DictReader(f))
            self.assertEqual([(int(t['valid_m']), int(t['valid_n'])) for t in coords],
                             [(10, 64), (1, 64), (10, 1), (1, 1)])
            with (run/'act.mem').open() as f:
                np.testing.assert_array_equal(matrix(f, 3, 10, 8), a[:10].T)
                np.testing.assert_array_equal(matrix(f, 3, 10, 8), np.pad(a[10:].T, ((0, 0), (0, 9))))
            with (run/'resident_w.mem').open() as f:
                matrix(f, 3, 128, 4)
                tail = matrix(f, 3, 128, 4)
                np.testing.assert_array_equal(tail[:, 0], (b[:, -1] & 15) - 8)
                np.testing.assert_array_equal(tail[:, 1], b[:, -1] >> 4)
                self.assertFalse(tail[:, 2:].any())
                self.assertEqual(f.read(), '')
            words = (run/'plane.mem').read_text().splitlines()
            self.assertEqual(len(words), 4 * 4 * 10 * 2)
            # First beat is descending row 9, even columns (L64, 128/64=2 slots).
            acc = int(words[0].split()[0], 16)
            self.assertEqual(acc & 0xffffffff, -int((b[1, 0] & 15) - 8) & 0xffffffff)


if __name__ == '__main__':
    unittest.main()
