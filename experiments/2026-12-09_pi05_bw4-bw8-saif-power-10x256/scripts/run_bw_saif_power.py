#!/usr/bin/env python3
"""Measure post-route 200-MHz gate-level SAIF core power & energy on captured pi0.5 Block 9 (KV-INT4)
at 4 GB/s and 8 GB/s for D1 (dense_l64), D2 (skip_l64), and D3 (skip_l64_snapshot_reuse on rzg_pblock_6cr).
Reuses the exact pi05_captured.py gate-level VCS SAIF + Vivado report_power pipeline.
"""
from __future__ import annotations

import argparse
import csv
import json
import os
import shutil
import sys
import tempfile
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = EXP_DIR.parents[1]
CAP_SCRIPTS = REPO_ROOT / 'experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/scripts'
sys.path.insert(0, str(CAP_SCRIPTS))

from compute_edap import DSP_LUT_WEIGHT
from pi05_captured import (
    PROFILES,
    atomic_json,
    digest,
    extract_expert_dir,
    normalize_captured_dataset,
    run_power_on_prepared_inputs,
    save_csv,
)

SERIAL_DCP = REPO_ROOT / 'build/registered-serial-10x256-af5acbf/v2_resident_registered_routed.dcp'
RZG_DCP = REPO_ROOT / 'outputs/2026-12-05_power_row-zero-gating-10x256/route/rzg_pblock_6cr/v2_resident_registered_routed.dcp'
DEFAULT_SAMPLES = REPO_ROOT / 'pi05_phaseq_gemm_samples.zip'
DEFAULT_OUT = REPO_ROOT / 'outputs/2026-12-09_pi05_bw4-bw8-saif-power-10x256'

# Audited u_dut core area from routed_hierarchy.rpt (identical DCPs)
CORE_AREA = {
    PROFILES[0]: (70073, 425),  # D1: dense_l64
    PROFILES[1]: (70073, 425),  # D2: skip_l64
    PROFILES[2]: (88850, 425),  # D3: skip_l64_snapshot_reuse (rzg_pblock_6cr)
}


def enrich_row(r: dict) -> dict:
    prof = r['profile']
    lut, dsp = CORE_AREA[prof]
    eq_lut = lut + DSP_LUT_WEIGHT * dsp
    macs = int(r['block_macs'])
    lat_ms = float(r['block_latency_ms'])
    gops = float(r['gops'])
    core_w = float(r['mean_core_dynamic_w'])
    core_mj = float(r['core_dynamic_energy_mj'])
    core_gops_w = gops / core_w if core_w > 0 else 0.0
    edap_j_s_eqlut = core_mj * lat_ms * 1e-6 * eq_lut
    edap_per_gmac2 = edap_j_s_eqlut / ((macs / 1e9) ** 2)
    return dict(
        input_gbps=int(r['input_gbps']),
        profile=prof,
        design='D1' if prof == PROFILES[0] else ('D2' if prof == PROFILES[1] else 'D3'),
        kv_bits=int(r['kv_bits']),
        block_macs=macs,
        block_cycles=int(r['block_cycles']),
        block_latency_ms=lat_ms,
        gops=gops,
        mean_core_dynamic_w=core_w,
        core_dynamic_energy_mj=core_mj,
        core_gops_per_w=core_gops_w,
        core_lut=lut,
        core_dsp=dsp,
        core_eq_lut=eq_lut,
        core_edap_per_gmac2=edap_per_gmac2,
        min_saif_match_pct=float(r['min_saif_match_pct']),
        checkpoint_dir=r['checkpoint_dir'],
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--samples', type=Path, default=DEFAULT_SAMPLES)
    parser.add_argument('--out', type=Path, default=DEFAULT_OUT)
    parser.add_argument('--evidence', type=Path, default=EXP_DIR / 'evidence')
    parser.add_argument('--rates', type=int, nargs='+', default=[4, 8])
    parser.add_argument('--vcs-jobs', type=int, default=10)
    parser.add_argument('--vivado-jobs', type=int, default=5)
    args = parser.parse_args()

    if not shutil.which('vcs') or not os.environ.get('XILINX_VIVADO'):
        raise SystemExit('Load VCS and set XILINX_VIVADO before running.')

    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    shared_compile = out / 'shared_compile'
    shared_compile.mkdir(exist_ok=True)

    inputs_dir = out / 'kv_int4_inputs'
    vectors_root = out / 'kv_int4_vectors'
    if not (inputs_dir / 'manifest.json').is_file():
        shm_base = Path('/dev/shm') if Path('/dev/shm').is_dir() else Path('/tmp')
        extract_scratch = Path(tempfile.mkdtemp(prefix='chipds_bw_extract_', dir=shm_base))
        try:
            raw_expert = extract_expert_dir(args.samples.resolve(strict=True), extract_scratch)
            normalize_captured_dataset(raw_expert, inputs_dir, kv_bits=4)
        finally:
            shutil.rmtree(extract_scratch, ignore_errors=True)

    all_rows = []
    for rate in args.rates:
        print(f'=== Starting post-route gate-level SAIF power @ {rate} GB/s (KV-INT4, D1/D2/D3) ===', flush=True)
        rate_out = out / f'bw{rate}gbps'
        blk_rows = run_power_on_prepared_inputs(
            inputs_dir,
            rate_out / 'power',
            SERIAL_DCP,
            RZG_DCP,
            rate=rate,
            vcs_jobs=args.vcs_jobs,
            vivado_jobs=args.vivado_jobs,
            shared_compile_dir=shared_compile,
            gate_cache=None,
            gated_snapshot_only=False,
            full_saif=False,
            vectors_root=vectors_root,
        )
        for r in blk_rows:
            all_rows.append(enrich_row(r))

    args.evidence.mkdir(parents=True, exist_ok=True)
    save_csv(args.evidence / 'bw_power_summary.csv', all_rows)
    # Also copy per-rate group & block CSVs into evidence/ for full auditability
    for rate in args.rates:
        src_p = out / f'bw{rate}gbps/power'
        dst_p = args.evidence / f'bw{rate}gbps'
        dst_p.mkdir(parents=True, exist_ok=True)
        for fname in ('block_power.csv', 'groups_power.csv', 'power_manifest.json'):
            if (src_p / fname).is_file():
                shutil.copy2(src_p / fname, dst_p / fname)

    atomic_json(args.evidence / 'summary.json', dict(
        experiment='pi05_bw4_bw8_gate_saif_power_10x256',
        serial_dcp=str(SERIAL_DCP),
        rzg_dcp=str(RZG_DCP),
        serial_dcp_sha256=digest(SERIAL_DCP),
        rzg_dcp_sha256=digest(RZG_DCP),
        rates_gbps=args.rates,
        rows=all_rows,
    ))
    print(f'=== COMPLETED {args.rates} GB/s GATE-LEVEL SAIF POWER ===', flush=True)
    for r in all_rows:
        print(f"  {r['input_gbps']:2d} GB/s | {r['design']} ({r['profile']:23s}): "
              f"{r['gops']:6.2f} GOPS | {r['block_latency_ms']:6.3f} ms | "
              f"{r['mean_core_dynamic_w']:.3f} W | {r['core_dynamic_energy_mj']:6.3f} mJ | "
              f"EDAP/GMAC^2={r['core_edap_per_gmac2']:.3f} | min_match={r['min_saif_match_pct']:.1f}%",
              flush=True)


if __name__ == '__main__':
    main()
