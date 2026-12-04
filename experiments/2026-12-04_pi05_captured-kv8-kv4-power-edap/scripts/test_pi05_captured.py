"""Unit tests for captured pi05 dataset normalization and Scheme A INT8->INT4 KV quantization."""
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
import zipfile

import numpy as np

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
sys.path.insert(0, str(SCRIPT_DIR))
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from pi05_captured import (extract_expert_dir, normalize_captured_dataset,
                           quantize_int8_to_int4_symmetric_per_col)
from replay_lib import digest
from vectors import fused_entry, prepare


class Pi05CapturedTest(unittest.TestCase):
    def test_scheme_a_int4_quantization_range_and_zero_safety(self):
        rng = np.random.default_rng(7)
        b = rng.integers(-128, 128, size=(64, 128), dtype=np.int16).astype(np.int8)
        b[:, 0] = 0
        b[:, 1] = 0
        b[0, 1] = -128
        b[1, 1] = 112
        q = quantize_int8_to_int4_symmetric_per_col(b)
        self.assertEqual(q.dtype, np.int8)
        self.assertEqual(q.shape, b.shape)
        self.assertGreaterEqual(int(q.min()), -8)
        self.assertLessEqual(int(q.max()), 7)
        np.testing.assert_array_equal(q[:, 0], 0)
        self.assertEqual(int(q[0, 1]), -8)
        self.assertEqual(int(q[1, 1]), 7)

    def test_extract_and_normalize_phaseq_zip_both_kv8_and_kv4(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            raw_exp = root / 'src/candidates/expert'
            raw_exp.mkdir(parents=True)
            rng = np.random.default_rng(19)

            ops_meta = []
            shared_x = rng.integers(-60, 60, size=(50, 32), dtype=np.int16).astype(np.int8)
            for name, m, k, n, bits, lhs_shape in [
                ('q_proj', 50, 32, 64, 4, [1, 50, 32]),
                ('k_proj', 50, 32, 16, 4, [1, 50, 32]),
                ('v_proj', 50, 32, 16, 4, [1, 50, 32]),
                ('qk', 50, 16, 40, 8, [1, 8, 50, 16]),
                ('pv', 50, 40, 16, 8, [1, 8, 50, 40]),
                ('o_proj', 50, 64, 32, 4, [1, 50, 64]),
                ('gate_proj', 50, 32, 64, 4, [1, 50, 32]),
                ('up_proj', 50, 32, 64, 4, [1, 50, 32]),
                ('down_proj', 50, 64, 32, 4, [1, 50, 64]),
            ]:
                a = shared_x if name in ('q_proj', 'k_proj', 'v_proj', 'gate_proj', 'up_proj') else (
                    rng.integers(-60, 60, size=(m, k), dtype=np.int16).astype(np.int8))
                low, high = (-8, 8) if bits == 4 else (-128, 128)
                b = rng.integers(low, high, size=(k, n), dtype=np.int16).astype(np.int8)
                bias = np.zeros(n, dtype=np.int32)
                normal = a.astype(np.int32) @ b.astype(np.int32)
                fpath = raw_exp / f'{name}.npz'
                np.savez(fpath, a_mk=a, b_kn=b, rhs_bits=np.int8(bits), bias_i32=bias, normal_i32=normal)
                ops_meta.append(dict(
                    operator=name, m=m, k=k, n=n, rhs_bits=bits, lhs_shape=lhs_shape,
                    file=fpath.name, sha256=digest(fpath), sample_lhs_skip=[0.25] * 4,
                    scales={'a_interval': 0.01},
                ))
            (raw_exp / 'manifest.json').write_text(json.dumps(dict(
                component='expert', block=3, layers=18, sample_batch=0, sample_head=0, operators=ops_meta
            )))

            zpath = root / 'samples.zip'
            with zipfile.ZipFile(zpath, 'w') as zf:
                for f in raw_exp.iterdir():
                    zf.write(f, f'candidates/expert/{f.name}')

            extracted = extract_expert_dir(zpath, root / 'scratch')
            m8 = normalize_captured_dataset(extracted, root / 'kv8', kv_bits=8)
            m4 = normalize_captured_dataset(extracted, root / 'kv4', kv_bits=4)
            self.assertEqual(m8['logical_macs'], m4['logical_macs'])
            self.assertEqual(m8['query_heads'], 8)

            # Verify KV tile reduction: INT8 qk uses 2 W4 passes, INT4 qk uses 1 W4 pass!
            qk_s8 = [m8['operators'][k] for k in m8['jobs']['qk']]
            qk_s4 = [m4['operators'][k] for k in m4['jobs']['qk']]
            g8 = prepare(root / 'kv8', root / 'prep_qk8', fused_entry('qk', qk_s8, p=10),
                         paired=False, members=qk_s8, p=10, c=256)
            g4 = prepare(root / 'kv4', root / 'prep_qk4', fused_entry('qk', qk_s4, p=10),
                         paired=False, members=qk_s4, p=10, c=256)
            self.assertEqual(g8[0]['tiles'], 80)   # 2 passes * 40 M-tiles
            self.assertEqual(g4[0]['tiles'], 40)   # 1 pass   * 40 M-tiles
            self.assertEqual(g8[0]['reuse_tiles'], 40)
            self.assertEqual(g4[0]['reuse_tiles'], 40)


if __name__ == '__main__':
    unittest.main()
