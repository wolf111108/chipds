#!/usr/bin/env python3
"""Generate exact rational PoT vectors, independent of RTL guard/sticky logic.

Generated files belong in sim_v2/out and are reproducible from the seed.
The specification's hand-written golden vectors are checked before generation.
"""
from __future__ import annotations

import argparse
from fractions import Fraction
import hashlib
import json
from pathlib import Path
import random

ROOT = Path(__file__).resolve().parents[2]


def rational_quantize(acc: int, bias: int, exponent: int, int4: int):
    assert -(1 << 31) <= acc < (1 << 31)
    assert -(1 << 31) <= bias < (1 << 31)
    assert -31 <= exponent <= 31
    scaled = Fraction(acc + bias)
    scaled = scaled * (1 << exponent) if exponent >= 0 else scaled / (1 << -exponent)
    rounded = round(scaled)  # Fraction.__round__: exact nearest, ties to even.
    width = 4 if int4 else 8
    lo, hi = -(1 << (width - 1)), (1 << (width - 1)) - 1
    q = min(hi, max(lo, rounded))
    return rounded, q, int(q != rounded)


def generate(destination: Path, seed: int = 1, random_count: int = 4096):
    cases = json.loads((ROOT / 'docs/spec_v2/quantizer_vectors.json').read_text())['cases']
    vectors = []
    for case in cases:
        args = [case[k] for k in ('acc', 'bias', 'scale_exp', 'out_int4')]
        expected = rational_quantize(*args)
        assert expected == (int(case['expected_z']), case['expected_q'], case['expected_saturated']), case['id']
        vectors.append(args)
    corners = [-(1 << 31), -(1 << 31) + 1, -259, -19, -5, -1, 0, 1, 3, 15, 255, (1 << 31) - 1]
    for e in range(-31, 32):
        for fmt in (0, 1):
            for a in corners:
                for b in corners:
                    vectors.append([a, b, e, fmt])
    rng = random.Random(seed)
    for _ in range(random_count):
        vectors.append([rng.randrange(-(1 << 31), 1 << 31), rng.randrange(-(1 << 31), 1 << 31), rng.randint(-31, 31), rng.randrange(2)])
    lines = []
    for index, (a, b, e, fmt) in enumerate(vectors):
        _, q, saturated = rational_quantize(a, b, e, fmt)
        # Exercise all 82 metadata bits; a unique low 32-bit index exposes swaps.
        meta = ((rng.getrandbits(50) << 32) | index) & ((1 << 82) - 1)
        lines.append(f'{a & 0xffffffff:08x} {b & 0xffffffff:08x} {e & 127:02x} {fmt:x} {q & 255:02x} {saturated:x} {meta:021x}\n')
    data = ''.join(lines).encode()
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(data)
    receipt = {'seed': seed, 'vectors': len(vectors), 'spec_vectors': len(cases), 'random_vectors': random_count,
               'sha256': hashlib.sha256(data).hexdigest(), 'oracle': 'Python Fraction + exact ties-to-even round'}
    destination.with_suffix('.json').write_text(json.dumps(receipt, indent=2) + '\n')
    return receipt


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--seed', type=int, default=1)
    parser.add_argument('--random-count', type=int, default=4096)
    options = parser.parse_args()
    print(json.dumps(generate(options.output, options.seed, options.random_count), indent=2))

