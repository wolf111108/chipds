#!/usr/bin/env python3
"""P1: Controlled 17-point (10%--90%, step 5%) shared BG sparsity sweep on 10x256 RTL."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np

EXP_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = EXP_DIR.parents[1]
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from replay_lib import (CLOCK_PERIOD_NS, compile_rtl_pair, digest,
                        run_rtl_trace, save_csv, write_json)
from vectors import pack_skip_rates, write_group

# Exact 10x256 gate-projection sweep geometry (zero row padding: M=50 = 5 * 10)
P, C, K, M, N, LANES, RATE_GBPS = 10, 256, 720, 50, 2048, 64, 16
M_TILES = M // P          # 5
N_TILES = N // C          # 8
TILES = M_TILES * N_TILES # 40
GROUPS = M_TILES * K * 4  # 14,400 (exact multiple of 100 -> 144 * pct integer zero groups)
MACS = M * K * N          # 73,728,000
PERCENTAGES = tuple(range(10, 91, 5))
SEED = 20261207

PROFILES = (
    # (name, use_snapshot, skip, reuse_tiles)
    ('D1_dense_l64', False, 0, 1),
    ('D2_skip_l64', False, 1, 1),
    ('D3_skip_snapshot_reuse', True, 1, M_TILES),
)


def _signed_a8_from_compensated_digits(rng: np.random.Generator, zero_mask: np.ndarray) -> np.ndarray:
    """Synthesize signed INT8 activations A[M, K] whose P=10 compensated BG2 zero mask matches zero_mask[M_TILES, K, 4]."""
    a = np.zeros((M, K), dtype=np.int8)
    for mt in range(M_TILES):
        r0, r1 = mt * P, (mt + 1) * P
        # Note: in compensated two's-complement BG2, u_0 = (3 - b_0) + 1 in [1, 4] for all negative values.
        # Therefore any (mt, k) with zero_mask[mt, k, 0] == True MUST have non-negative tokens (sign = 0).
        signs = rng.integers(0, 2, size=(P, K), dtype=np.int32)
        signs[:, zero_mask[mt, :, 0]] = 0

        mag = np.zeros((P, K), dtype=np.int32)
        for g in range(4):
            active_k = np.flatnonzero(~zero_mask[mt, :, g])
            if active_k.size == 0:
                continue
            hi = 2 if g == 3 else 4
            digits = rng.integers(0, hi, size=(P, active_k.size), dtype=np.int32)
            if g == 0:
                # Negative values require u_0 >= 1 so two's-complement compensation reproduces (u_0, u_1, u_2, u_3) exactly.
                neg = signs[:, active_k] == 1
                digits = np.where(neg, rng.integers(1, 4, size=(P, active_k.size), dtype=np.int32), digits)
            all_zero = np.all(digits == 0, axis=0)
            if np.any(all_zero):
                bad = np.flatnonzero(all_zero)
                pick_row = rng.integers(0, P, size=bad.size)
                digits[pick_row, bad] = rng.integers(1, hi, size=bad.size, dtype=np.int32)
            mag[:, active_k] += digits << (2 * g)
        vals = np.where(signs == 1, -mag, mag)
        a[r0:r1, :] = vals.astype(np.int8)
    return a


def prepare_vectors(vec_root: Path) -> dict[int, dict]:
    """Generate nested 10%--90% (17-point) P=10 vector sets sharing a single W4 matrix."""
    rng = np.random.default_rng(SEED)
    # Shared signed W4 matrix [-8, 7]
    w_kn = rng.integers(-8, 8, size=(K, N), dtype=np.int8)
    # Single random permutation of all 14,400 (mt, k, g) groups so masks are strictly nested across 10%..90%
    perm = rng.permutation(GROUPS)

    meta_by_pct: dict[int, dict] = {}
    for pct in PERCENTAGES:
        pdir = vec_root / f'bg{pct:02d}'
        meta_path = pdir / 'meta.json'
        zeros = GROUPS * pct // 100
        assert zeros * 100 == GROUPS * pct
        expected_dense_issues = GROUPS * N_TILES
        expected_skip_issues = (GROUPS - zeros) * N_TILES

        if meta_path.is_file():
            meta = json.loads(meta_path.read_text())
            if (meta.get('seed') == SEED and meta.get('p') == P and meta.get('bg_percent') == pct
                    and meta.get('skip_issues') == expected_skip_issues):
                meta_by_pct[pct] = meta
                continue

        pdir.mkdir(parents=True, exist_ok=True)
        mask_flat = np.zeros(GROUPS, dtype=bool)
        mask_flat[perm[:zeros]] = True
        zero_mask = mask_flat.reshape(M_TILES, K, 4)

        a_mk = _signed_a8_from_compensated_digits(np.random.default_rng(SEED + pct), zero_mask)
        plane_rates = pack_skip_rates(a_mk, P)
        overall_skip = float(np.mean(plane_rates))
        if abs(overall_skip * 100.0 - pct) > 1e-9:
            raise ValueError(f'bg{pct:02d}: achieved skip {overall_skip*100:.6f}% != {pct}%')

        reconstructed = np.zeros((M, N), dtype=np.int32)
        gmeta = write_group(pdir, a_mk, w_kn, 4, K, reconstructed, paired=False, p=P, c=C)
        exact = a_mk.astype(np.int32) @ w_kn.astype(np.int32)
        if not np.array_equal(reconstructed, exact):
            raise ValueError(f'bg{pct:02d}: reconstructed reference mismatch')
        if gmeta['dense_issues'] != expected_dense_issues or gmeta['skip_issues'] != expected_skip_issues:
            raise ValueError(f'bg{pct:02d}: issue count mismatch {gmeta}')

        meta = dict(
            seed=SEED, p=P, c=C, m=M, k=K, n=N, tiles=TILES, reuse_tiles=M_TILES,
            bg_percent=pct, plane_skip_rates=plane_rates,
            dense_issues=expected_dense_issues, skip_issues=expected_skip_issues,
            sha256={fn: digest(pdir / fn) for fn in ('act.mem', 'weight.mem', 'resident_w.mem', 'plane.mem')},
        )
        write_json(meta_path, meta)
        meta_by_pct[pct] = meta
        print(f'[prepare] bg{pct:02d}: skip={overall_skip*100:.2f}%, skip_issues={expected_skip_issues}')
    return meta_by_pct


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=REPO_ROOT / 'outputs/2026-12-07_pi05_17pt-sparsity-sweep-10x256')
    parser.add_argument('--evidence', type=Path, default=EXP_DIR / 'evidence')
    parser.add_argument('--rates', type=str, default=str(RATE_GBPS),
                        help='Comma-separated bandwidths in GB/s, e.g. 4,8,16')
    parser.add_argument('--prepare-only', action='store_true', help='Only generate and verify 17 vector sets (no VCS).')
    args = parser.parse_args()
    rates = [int(x.strip()) for x in args.rates.split(',') if x.strip()]

    out = args.out.resolve()
    vec_root = out / 'vectors'
    out.mkdir(parents=True, exist_ok=True)
    meta_by_pct = prepare_vectors(vec_root)
    if args.prepare_only:
        print(f'Prepared and verified all {len(PERCENTAGES)} vector sets in {vec_root}.')
        return

    print('[compile] Building 10x256 serial and snapshot VCS RTL executables...')
    exes = compile_rtl_pair(out, p=P, c=C, lanes=LANES, snapshots=(False, True), row_zero_gate=False)

    all_rows = []
    all_pivots = []
    for rate in rates:
        print(f'\n=== Running 17-point 10x256 sweep @ {rate} GB/s ===', flush=True)
        rows = []
        pivot = []
        for pct in PERCENTAGES:
            meta = meta_by_pct[pct]
            pdir = vec_root / f'bg{pct:02d}'
            by_prof = {}
            for prof_name, use_snap, skip, reuse in PROFILES:
                expect = meta['skip_issues'] if skip else meta['dense_issues']
                work = (out / 'runs' / f'bg{pct:02d}' / prof_name if rate == RATE_GBPS
                        else out / f'runs_gbps_{rate:02d}' / f'bg{pct:02d}' / prof_name)
                res = run_rtl_trace(
                    exes[use_snap], pdir, work, tiles=TILES, skip=skip, expect_issues=expect,
                    rate=rate, k=K, reuse=reuse, p=P, c=C,
                )
                cycles = res['cycles']
                latency_ms = cycles * CLOCK_PERIOD_NS / 1e6
                gops = 2.0 * MACS / (cycles * CLOCK_PERIOD_NS)
                row = dict(
                    gbps=rate,
                    target_percent=pct,
                    profile=prof_name,
                    p=P, c=C, m=M, k=K, n=N, tiles=TILES, reuse_tiles=reuse,
                    logical_macs=MACS,
                    issues=res['issues'],
                    cycles=cycles,
                    latency_ms=latency_ms,
                    throughput_gops=gops,
                    compute_cycles=res['compute_cycles'],
                    drain_cycles=res['drain_cycles'],
                    compute_drain_overlap=res['compute_drain_overlap'],
                    load_only_cycles=res['load_only_cycles'],
                    control_cycles=res['control_cycles'],
                )
                by_prof[prof_name] = row
                rows.append(row)
            d1_cy = by_prof['D1_dense_l64']['cycles']
            for r in by_prof.values():
                r['speedup_vs_dense'] = d1_cy / r['cycles']
            piv = dict(
                gbps=rate,
                bg_pct=pct,
                D1_dense_gops=by_prof['D1_dense_l64']['throughput_gops'],
                D2_skip_gops=by_prof['D2_skip_l64']['throughput_gops'],
                D3_full_gops=by_prof['D3_skip_snapshot_reuse']['throughput_gops'],
                D2_speedup=by_prof['D2_skip_l64']['speedup_vs_dense'],
                D3_speedup=by_prof['D3_skip_snapshot_reuse']['speedup_vs_dense'],
                D1_cycles=by_prof['D1_dense_l64']['cycles'],
                D2_cycles=by_prof['D2_skip_l64']['cycles'],
                D3_cycles=by_prof['D3_skip_snapshot_reuse']['cycles'],
            )
            pivot.append(piv)
            print(
                f"[{rate:2d} GB/s bg{pct:02d}] D1={piv['D1_dense_gops']:.1f} | "
                f"D2={piv['D2_skip_gops']:.1f} ({piv['D2_speedup']:.2f}x) | "
                f"D3={piv['D3_full_gops']:.1f} GOPS ({piv['D3_speedup']:.2f}x)",
                flush=True,
            )
        all_rows.extend(rows)
        all_pivots.extend(pivot)

    args.evidence.mkdir(parents=True, exist_ok=True)
    if len(rates) == 1 and rates[0] == RATE_GBPS:
        save_csv(args.evidence / 'metrics.csv', all_rows)
        save_csv(args.evidence / 'pivot_gops.csv', all_pivots)
    else:
        save_csv(args.evidence / 'multibw_metrics.csv', all_rows)
        save_csv(args.evidence / 'multibw_pivot.csv', all_pivots)
    write_json(args.evidence / 'summary.json', dict(
        experiment='P1_17pt_sparsity_sweep_10x256',
        geometry=dict(p=P, c=C, m=M, k=K, n=N, lanes=LANES, rates_gbps=rates, clock_mhz=200.0),
        seed=SEED,
        points=len(PERCENTAGES),
        runs=len(all_rows),
        pivot=all_pivots,
    ))
    print(f'DONE: wrote evidence in {args.evidence} ({len(all_rows)} VCS runs passed).')


if __name__ == '__main__':
    main()
