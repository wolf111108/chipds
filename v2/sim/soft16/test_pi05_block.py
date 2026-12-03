"""Check the physical BG distribution and all-head workload accounting."""
from tempfile import TemporaryDirectory
from pathlib import Path
import unittest

import numpy as np

from pi05_block import DEFAULT_PREFIX, HEADS, bg50, block_macs, generate
from phaseq_vectors import pack_skip_rates


class Pi05BlockTest(unittest.TestCase):
    def test_bg50_counts_real_lanes_signed_codes_and_odd_tails(self):
        for bits in (4, 8):
            for rows, k in ((1, 5), (10, 15), (23, 7)):
                with self.subTest(bits=bits, rows=rows, k=k):
                    a = bg50(np.random.default_rng(71), rows, k, bits)
                    np.testing.assert_array_equal(a, bg50(np.random.default_rng(71), rows, k, bits))
                    self.assertGreaterEqual(a.min(), -(1 << (bits - 1)))
                    self.assertLess(a.max(), 1 << (bits - 1))
                    self.assertAlmostEqual(np.mean(pack_skip_rates(a, 10, bits)), 0.5)
        values = bg50(np.random.default_rng(42), 50, 17, 8, nonnegative=True)
        self.assertGreaterEqual(values.min(), 0)
        self.assertAlmostEqual(np.mean(pack_skip_rates(values, 10)), 0.5)

    def test_default_workload(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)/'inputs'
            m = generate(root, DEFAULT_PREFIX, 23)
            self.assertEqual((m['kv_tokens'], len(m['operators']), len(m['jobs'])), (1018, 25, 22))
            self.assertEqual(m['logical_macs'], 1079853056)
            self.assertEqual(block_macs(969) - block_macs(968), 2 * 8 * 50 * 256)
            def tensor(name, field):
                with np.load(root/m['operators'][name]['file']) as f:
                    return f[field]
            for names in [('q_proj','k_proj','v_proj'), ('gate_proj','up_proj'), ('attn_mod','ffn_mod')]:
                for name in names[1:]:
                    np.testing.assert_array_equal(tensor(names[0], 'a_mk'), tensor(name, 'a_mk'))
            for op in ('qk', 'pv'):
                first = tensor(f'{op}.h0', 'b_kn')
                for h in range(1, HEADS):
                    np.testing.assert_array_equal(first, tensor(f'{op}.h{h}', 'b_kn'))
                    self.assertFalse(np.array_equal(tensor(f'{op}.h0', 'a_mk'), tensor(f'{op}.h{h}', 'a_mk')))
            self.assertEqual(tensor('attn_mod','a_mk').shape, (1, 1024))
            self.assertEqual(tensor('ffn_mod','b_kn').shape, (1024, 3072))


if __name__ == '__main__':
    unittest.main()
