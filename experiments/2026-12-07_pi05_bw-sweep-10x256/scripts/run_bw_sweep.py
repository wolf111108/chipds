#!/usr/bin/env python3
"""10x256 External Bandwidth Sweep (2..32 GB/s) on Captured pi0.5 Block 9 (KV-INT4) + bg90."""
from __future__ import annotations

import argparse
import csv
import json
import sys
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = EXP_DIR.parents[1]
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))
sys.path.insert(0, str(REPO_ROOT / 'experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/scripts'))

import pi05_captured as cap
from block_runner import PROFILES, report_block, run_operator
from replay_lib import CLOCK_PERIOD_NS, compile_rtl_pair, digest, run_rtl_trace, save_csv, write_json
from vectors import LANES, fused_entry, output_slices

RATES = (2, 4, 8, 12, 16, 24, 32)
P, C = 10, 256
DEFAULT_SAMPLES = REPO_ROOT / 'pi05_phaseq_gemm_samples.zip'
DEFAULT_BG90_DIR = REPO_ROOT / 'outputs/2026-12-07_pi05_17pt-sparsity-sweep-10x256/vectors/bg90'


def run_pi05_at_rate(inputs_dir: Path, rtl_out: Path, rate: int, shared_runs: dict) -> tuple[list[dict], list[dict]]:
    """Run all 6 captured pi0.5 Block 9 operators (KV-INT4) at a given input_gbps, reusing compiled VCS binaries."""
    rtl_out.mkdir(parents=True, exist_ok=True)
    manifest = json.loads((inputs_dir / 'manifest.json').read_text())
    jobs, records = manifest['jobs'], manifest['operators']
    groups, operators = [], []
    for job, keys in jobs.items():
        sources = [records[k] for k in keys]
        entry = fused_entry(job, sources, p=P) if len(sources) > 1 else sources[0]
        parts, rows = run_operator(
            rtl_out, inputs_dir, rtl_out / job, entry, sources, job, 'w4',
            PROFILES, rate, 'vcs', P, C, shared_runs, False,
        )
        for r in rows:
            r['operator'] = job
        groups.extend(parts)
        operators.extend(rows)
    save_csv(rtl_out / 'groups.csv', groups)
    save_csv(rtl_out / 'operators.csv', operators)
    report_block(
        rtl_out, operators, manifest['block'], rate, True, P, C,
        expected_jobs=set(jobs), attention_heads=manifest['query_heads'],
        attention_method=manifest['attention_method'], layers=manifest['layers'],
    )
    with (rtl_out / 'block.csv').open() as f:
        block_rows = list(csv.DictReader(f))
    return block_rows, groups


def run_bg90_sweep(bg90_dir: Path, out: Path, exes: dict[bool, Path]) -> list[dict]:
    """Sweep 2..32 GB/s on the P1 10x256 bg90 gate projection (50x720x2048, 90% shared skip)."""
    meta = json.loads((bg90_dir / 'meta.json').read_text())
    k, tiles, reuse_tiles = meta['k'], meta['tiles'], meta['reuse_tiles']
    macs = meta['m'] * meta['k'] * meta['n']
    profs = (
        ('D1_dense_l64', False, 0, 1),
        ('D2_skip_l64', False, 1, 1),
        ('D3_skip_snapshot_reuse', True, 1, reuse_tiles),
    )
    pivot = []
    for rate in RATES:
        by_p = {}
        for pname, use_snap, skip, reuse in profs:
            expect = meta['skip_issues'] if skip else meta['dense_issues']
            work = out / 'bg90' / f'gbps_{rate:02d}' / pname
            res = run_rtl_trace(
                exes[use_snap], bg90_dir, work, tiles=tiles, skip=skip, expect_issues=expect,
                rate=rate, k=k, reuse=reuse, p=P, c=C,
            )
            gops = 2.0 * macs / (res['cycles'] * CLOCK_PERIOD_NS)
            by_p[pname] = dict(cycles=res['cycles'], gops=gops, load_only=res['load_only_cycles'])
        pivot.append(dict(
            gbps=rate,
            D1_gops=by_p['D1_dense_l64']['gops'],
            D2_gops=by_p['D2_skip_l64']['gops'],
            D3_gops=by_p['D3_skip_snapshot_reuse']['gops'],
            D3_vs_D2_speedup=by_p['D2_skip_l64']['cycles'] / by_p['D3_skip_snapshot_reuse']['cycles'],
            D1_cycles=by_p['D1_dense_l64']['cycles'],
            D2_cycles=by_p['D2_skip_l64']['cycles'],
            D3_cycles=by_p['D3_skip_snapshot_reuse']['cycles'],
            D2_load_only=by_p['D2_skip_l64']['load_only'],
            D3_load_only=by_p['D3_skip_snapshot_reuse']['load_only'],
        ))
        print(f"[bg90 {rate:2d} GB/s] D1={by_p['D1_dense_l64']['gops']:.1f} | "
              f"D2={by_p['D2_skip_l64']['gops']:.1f} | D3={by_p['D3_skip_snapshot_reuse']['gops']:.1f} GOPS "
              f"(D3/D2={pivot[-1]['D3_vs_D2_speedup']:.2f}x)", flush=True)
    return pivot


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--samples', type=Path, default=DEFAULT_SAMPLES)
    parser.add_argument('--bg90-dir', type=Path, default=DEFAULT_BG90_DIR)
    parser.add_argument('--out', type=Path, default=REPO_ROOT / 'outputs/2026-12-07_pi05_bw-sweep-10x256')
    parser.add_argument('--evidence', type=Path, default=EXP_DIR / 'evidence')
    parser.add_argument('--prepare-only', action='store_true')
    args = parser.parse_args()

    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    inputs_dir = out / 'inputs_kv4'
    if not (inputs_dir / 'manifest.json').is_file():
        raw_dir = cap.extract_expert_dir(args.samples, out)
        cap.normalize_captured_dataset(raw_dir, inputs_dir, kv_bits=4)
    print(f'[prepare] Ready KV-INT4 captured Block 9 inputs at {inputs_dir}', flush=True)
    if args.prepare_only:
        return

    # Shared VCS binary cache across all 7 rates for block_runner.run_operator
    shared_runs: dict = {}
    all_block_rows = []
    pi05_pivot = []
    for rate in RATES:
        print(f'\n=== Running pi0.5 Block 9 (KV-INT4) @ {rate} GB/s ===', flush=True)
        brows, groups = run_pi05_at_rate(inputs_dir, out / f'pi05_gbps_{rate:02d}', rate, shared_runs)
        by_prof = {r['profile']: r for r in brows}
        for prof in PROFILES:
            r = by_prof[prof]
            p_groups = [g for g in groups if g['profile'] == prof]
            tot_bytes = sum(int(g['ia_bytes']) + int(g['weight_bytes']) for g in p_groups)
            load_only = sum(int(g['load_only_cycles']) for g in p_groups)
            all_block_rows.append(dict(
                gbps=rate,
                profile=prof,
                block_cycles=int(r['block_cycles']),
                block_latency_ms=float(r['block_latency_ms']),
                gops=float(r['gops']),
                speedup_vs_dense=float(r['speedup_vs_dense']),
                issue_rate_pct=float(r['issue_rate_pct']),
                input_mb=tot_bytes / 1e6,
                load_only_cycles=load_only,
            ))
        d1 = by_prof['dense_l64']
        d2 = by_prof['skip_l64']
        d3 = by_prof['skip_l64_snapshot_reuse']
        pi05_pivot.append(dict(
            gbps=rate,
            D1_gops=float(d1['gops']),
            D2_gops=float(d2['gops']),
            D3_gops=float(d3['gops']),
            D1_ms=float(d1['block_latency_ms']),
            D2_ms=float(d2['block_latency_ms']),
            D3_ms=float(d3['block_latency_ms']),
            D2_vs_D1_speedup=float(d2['speedup_vs_dense']),
            D3_vs_D1_speedup=float(d3['speedup_vs_dense']),
            D3_vs_D2_speedup=float(d2['block_cycles']) / float(d3['block_cycles']),
        ))
        print(f"[pi0.5 {rate:2d} GB/s] D1={float(d1['gops']):.1f} | D2={float(d2['gops']):.1f} | "
              f"D3={float(d3['gops']):.1f} GOPS (D3/D2={pi05_pivot[-1]['D3_vs_D2_speedup']:.2f}x)", flush=True)

    # Normalize D2/D3 % of 32-GB/s saturated throughput
    d2_peak = pi05_pivot[-1]['D2_gops']
    d3_peak = pi05_pivot[-1]['D3_gops']
    for row in pi05_pivot:
        row['D2_pct_of_32gbps'] = 100.0 * row['D2_gops'] / d2_peak
        row['D3_pct_of_32gbps'] = 100.0 * row['D3_gops'] / d3_peak

    # Also run high-sparsity bg90 bandwidth sweep if P1 vectors exist
    bg90_pivot = []
    if (args.bg90_dir / 'meta.json').is_file():
        print('\n=== Running P1 bg90 (90% skip) Bandwidth Sweep ===', flush=True)
        exes = compile_rtl_pair(out, p=P, c=C, lanes=LANES, snapshots=(False, True), row_zero_gate=False)
        bg90_pivot = run_bg90_sweep(args.bg90_dir, out, exes)

    args.evidence.mkdir(parents=True, exist_ok=True)
    save_csv(args.evidence / 'pi05_block9_bw_sweep.csv', all_block_rows)
    save_csv(args.evidence / 'pi05_block9_bw_pivot.csv', pi05_pivot)
    if bg90_pivot:
        save_csv(args.evidence / 'bg90_bw_pivot.csv', bg90_pivot)
    write_json(args.evidence / 'summary.json', dict(
        experiment='10x256_external_bandwidth_sweep',
        rates_gbps=list(RATES),
        pi05_block9_kv4=pi05_pivot,
        bg90_gate=bg90_pivot,
    ))
    print(f'\nDONE: wrote bandwidth sweep evidence to {args.evidence}')


if __name__ == '__main__':
    main()
