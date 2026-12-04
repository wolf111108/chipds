#!/usr/bin/env python3
"""Compute block-level and per-operator EDAP and workload-normalized EDAP/MAC^2."""
from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

DSP_LUT_WEIGHT = 72
DSP_COUNT = 425
LUT_RESOURCES = {
    'serial': {'u_dut': 70073, 'top': 72466},
    'snapshot': {'u_dut': 88773, 'top': 91166},
}


def compute_edap_tables(suite_dir: Path, out_dir: Path) -> None:
    summary = json.loads((suite_dir / 'suite_summary.json').read_text())
    block_rows = []
    for r in summary['block_power_rows']:
        kind = 'snapshot' if r['profile'] == 'skip_l64_snapshot_reuse' else 'serial'
        u_lut = LUT_RESOURCES[kind]['u_dut']
        t_lut = LUT_RESOURCES[kind]['top']
        u_eq = u_lut + DSP_LUT_WEIGHT * DSP_COUNT
        t_eq = t_lut + DSP_LUT_WEIGHT * DSP_COUNT
        macs = int(r['block_macs'])
        mac2 = float(macs) ** 2
        gmac2 = (macs / 1e9) ** 2
        d_s = float(r['block_latency_ms']) / 1e3
        e_core_j = float(r['core_dynamic_energy_mj']) / 1e3
        e_chip_j = float(r['total_on_chip_energy_mj']) / 1e3
        core_edap = e_core_j * d_s * u_eq
        top_lut_core_edap = e_core_j * d_s * t_eq
        chip_edap = e_chip_j * d_s * t_eq
        block_rows.append(dict(
            kv_bits=r['kv_bits'],
            profile=r['profile'],
            block_macs=macs,
            latency_ms=r['block_latency_ms'],
            core_energy_mj=r['core_dynamic_energy_mj'],
            on_chip_energy_mj=r['total_on_chip_energy_mj'],
            u_dut_lut=u_lut,
            top_lut=t_lut,
            dsp=DSP_COUNT,
            u_dut_eq_lut=u_eq,
            top_eq_lut=t_eq,
            core_edap_j_s_eqlut=core_edap,
            core_edap_per_mac2=core_edap / mac2,
            core_edap_per_gmac2=core_edap / gmac2,
            top_lut_core_edap_j_s_eqlut=top_lut_core_edap,
            top_lut_core_edap_per_gmac2=top_lut_core_edap / gmac2,
            on_chip_edap_j_s_eqlut=chip_edap,
            on_chip_edap_per_mac2=chip_edap / mac2,
            on_chip_edap_per_gmac2=chip_edap / gmac2,
        ))

    op_rows = []
    for kv_bits, sub in [(8, 'kv_int8'), (4, 'kv_int4')]:
        with (suite_dir / sub / 'power/operators_power.csv').open() as f:
            for r in csv.DictReader(f):
                kind = 'snapshot' if r['profile'] == 'skip_l64_snapshot_reuse' else 'serial'
                u_eq = LUT_RESOURCES[kind]['u_dut'] + DSP_LUT_WEIGHT * DSP_COUNT
                macs = int(r['logical_macs'])
                mac2 = float(macs) ** 2
                gmac2 = (macs / 1e9) ** 2
                d_s = float(r['latency_ms']) / 1e3
                e_j = float(r['core_dynamic_energy_uj']) / 1e6
                edap = e_j * d_s * u_eq
                op_rows.append(dict(
                    kv_bits=kv_bits,
                    operator=r['operator'],
                    profile=r['profile'],
                    logical_macs=macs,
                    latency_ms=float(r['latency_ms']),
                    core_energy_uj=float(r['core_dynamic_energy_uj']),
                    u_dut_eq_lut=u_eq,
                    core_edap_j_s_eqlut=edap,
                    core_edap_per_mac2=edap / mac2,
                    core_edap_per_gmac2=edap / gmac2,
                ))

    out_dir.mkdir(parents=True, exist_ok=True)
    for name, rows in [('edap_summary.csv', block_rows), ('operators_edap.csv', op_rows)]:
        with (out_dir / name).open('w', newline='') as f:
            writer = csv.DictWriter(f, fieldnames=rows[0].keys())
            writer.writeheader()
            writer.writerows(rows)


def main() -> None:
    exp_dir = Path(__file__).resolve().parent.parent
    default_ev = exp_dir / 'evidence/pi05_captured_power_10x256_fb22ccb'
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--suite-dir', type=Path, default=default_ev)
    parser.add_argument('--out-dir', type=Path, default=default_ev)
    args = parser.parse_args()
    compute_edap_tables(args.suite_dir, args.out_dir)


if __name__ == '__main__':
    main()
