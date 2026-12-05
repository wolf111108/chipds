#!/usr/bin/env python3
"""Replay the captured pi05 Block 9 on the two row-gated snapshot implementations."""
import argparse
import csv
import fcntl
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from compute_edap import DSP_LUT_WEIGHT
from pi05_captured import (PROFILES, REPO_ROOT, SCRIPT_DIR, atomic_json, digest, extract_expert_dir,
                           normalize_captured_dataset, run_power_on_prepared_inputs, save_csv)
from replay_lib import command

REFERENCE = SCRIPT_DIR.parent / 'evidence/pi05_captured_power_10x256_fb22ccb'
ROUTE = REPO_ROOT / 'outputs/2026-12-05_power_row-zero-gating-10x256/route'
DEFAULT_OUT = ROUTE.parent / 'full_block'
ARMS = ('rzg_unconstrained', 'rzg_pblock_6cr')
PROFILE = PROFILES[2]
SCHEDULE = ('rhs_layout', 'tiles', 'reuse_tiles', 'issues', 'cycles', 'ia_bytes', 'weight_bytes')
METRICS = ('block_latency_ms', 'gops', 'mean_core_dynamic_w', 'core_dynamic_energy_mj',
           'mean_total_on_chip_w', 'total_on_chip_energy_mj', 'core_edap_j_s_eqlut',
           'core_edap_per_gmac2', 'on_chip_edap_j_s_eqlut', 'on_chip_edap_per_gmac2')


def read_json(path):
    return json.loads(path.read_text())


def profile_rows(path):
    with path.open() as f:
        return [row for row in csv.DictReader(f) if row['profile'] == PROFILE]


def parse_area(path):
    """Read inclusive core and top area from the same DCP used by report_power."""
    area = {}
    for line in path.read_text().splitlines():
        cols = [x.strip() for x in line.strip().strip('|').split('|')]
        if cols[0] == 'Instance':
            lut, dsp = cols.index('Total LUTs'), cols.index('DSP48 Blocks')
        if cols[0] in ('u_dut', 'v2_resident_registered'):
            scope = 'core' if cols[0] == 'u_dut' else 'top'
            area[scope] = (int(cols[lut].replace(',', '')), int(cols[dsp].replace(',', '')))
    if set(area) != {'core', 'top'} or any(n <= 0 or d != 425 for n, d in area.values()):
        raise ValueError(f'Incomplete 10x256 routed hierarchy in {path}: {area}')
    return area


def verify_schedule(ref, observed, full_saif):
    def keyed(rows):
        table = {(r['operator'], r['k']): r for r in rows}
        if not rows or len(table) != len(rows):
            raise ValueError('Missing or duplicated operator/K group')
        return table

    baseline, gated = keyed(ref), keyed(observed)
    if baseline.keys() != gated.keys():
        raise ValueError('Gated and archived operator/K groups differ')
    fields = SCHEDULE if full_saif else SCHEDULE + ('method', 'slice_spec')
    for key, row in gated.items():
        for f in fields:
            if row[f] != baseline[key][f]:
                raise ValueError(f'{key}: {f} {row[f]} != archived {baseline[key][f]}')
        if full_saif and (row['method'] != 'full' or row['slice_spec'] != 'full_' + row['tiles']):
            raise ValueError(f'{key}: missing full SAIF')


def block_metrics(block, area):
    result = {key: float(block[key]) for key in METRICS[:6]}
    macs = int(block['block_macs'])
    result.update(block_macs=macs, block_cycles=int(block['block_cycles']),
                  min_saif_match_pct=float(block['min_saif_match_pct']))
    for scope, energy, label in [('core', 'core_dynamic_energy_mj', 'core'),
                                 ('top', 'total_on_chip_energy_mj', 'on_chip')]:
        lut, dsp = area[scope]
        eq = lut + DSP_LUT_WEIGHT * dsp
        edap = result[energy] * result['block_latency_ms'] * 1e-6 * eq
        result.update({scope + '_lut': lut, scope + '_dsp': dsp, scope + '_eq_lut': eq,
                       label + '_edap_j_s_eqlut': edap,
                       label + '_edap_per_gmac2': edap / (macs / 1e9)**2})
    return result


def reference(bits):
    base = REFERENCE / f'kv_int{bits}'
    block, = profile_rows(base / 'power/block_power.csv')
    edap, = (r for r in profile_rows(REFERENCE / 'edap_summary.csv') if int(r['kv_bits']) == bits)
    area = {scope: (int(edap[key]), int(edap['dsp']))
            for scope, key in [('core', 'u_dut_lut'), ('top', 'top_lut')]}
    return block_metrics(block, area), profile_rows(base / 'power/groups_power.csv')


def compare(bits, arm, block, area, groups, full_saif):
    off, ref_groups = reference(bits)
    verify_schedule(ref_groups, groups, full_saif)
    on = block_metrics(block, area)
    if (int(block['kv_bits']), block['profile'], int(block['array_rows']), int(block['array_cols']),
        float(block['clock_mhz']), int(block['input_gbps']), on['block_macs'], on['block_cycles']) != (
            bits, PROFILE, 10, 256, 200.0, 16, off['block_macs'], off['block_cycles']):
        raise ValueError('Block configuration, cycles or logical workload differ from reference')
    row = dict(kv_bits=bits, arm=arm, reference='ungated_unconstrained_af5acbf',
               saif_method='full' if full_saif else 'archived_windows',
               groups=len(groups), operators=len({r['operator'] for r in groups}))
    for key in off:
        row['off_' + key] = off[key]
        row['on_' + key] = on[key]
        if key in METRICS:
            row[key + '_change_pct'] = 100 * (on[key] / off[key] - 1)
    return row


def run(args, out):
    if not shutil.which('vcs') or not os.environ.get('XILINX_VIVADO'):
        raise SystemExit('Load VCS and set XILINX_VIVADO to the Vivado installation.')
    vivado = (Path(os.environ['XILINX_VIVADO']) / 'bin/vivado').resolve(strict=True)
    samples = args.samples.resolve(strict=True)
    sample_sha = read_json(REFERENCE / 'suite_summary.json')['samples_sha256']
    if samples.is_file() and digest(samples) != sample_sha:
        raise ValueError('Sample ZIP differs from the archived capture')
    dcps = {arm: (args.route_root / arm / 'v2_resident_registered_routed.dcp').resolve(strict=True)
            for arm in ARMS}
    # Completed SAIF jobs can be resumed only for identical implementations, inputs and protocol.
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO_ROOT, text=True).strip()
    signature = dict(revision=revision, source_zip_sha256=sample_sha, full_saif=args.full_saif,
                     dcp_sha256={arm: digest(dcp) for arm, dcp in dcps.items()})
    stamp = out / 'run_identity.json'
    if stamp.exists() and read_json(stamp) != signature:
        raise ValueError(f'Inputs, implementation or protocol changed. Choose a fresh --out: {out}')
    if not stamp.exists() and any(p.name != '.lock' for p in out.iterdir()):
        raise ValueError(f'Choose an empty --out directory: {out}')
    atomic_json(stamp, signature)
    areas = {}
    for arm, dcp in dcps.items():
        audit = out / arm / 'audit'
        audit.mkdir(exist_ok=True, parents=True)
        command([vivado, '-mode', 'batch', '-nojournal', '-nolog', '-source',
                 SCRIPT_DIR / 'gated_snapshot_area.tcl', '-tclargs', dcp, arm, audit],
                audit, audit / 'vivado.log')
        if 'RZG_AUDIT_PASS' not in (audit / 'vivado.log').read_text():
            raise ValueError(f'Row-gating audit failed for {dcp}')
        areas[arm] = parse_area(audit / 'routed_hierarchy.rpt')
    result = []
    # Share identical W4 gate windows between KV8 and KV4 only within the same routed design.
    gate_cache = {arm: {} for arm in ARMS}
    with tempfile.TemporaryDirectory(prefix='capture_', dir=out) as tmp:
        src = extract_expert_dir(samples, Path(tmp))
        for bits in (8, 4):
            tag = f'kv_int{bits}'
            canonical = read_json(REFERENCE / tag / 'inputs_manifest.json')
            if digest(src / 'manifest.json') != canonical['source_manifest_sha256']:
                raise ValueError('Source manifest differs from archived Block 9')
            inputs = out / tag / 'inputs'
            manifest = normalize_captured_dataset(src, inputs, kv_bits=bits)
            if manifest != canonical:
                raise ValueError(f'{tag}: normalized capture differs from the archived operator manifest')
            for arm, dcp in dcps.items():
                root = out / arm
                power = root / tag / 'power'
                block, = run_power_on_prepared_inputs(
                    inputs, power, None, dcp, 16, args.vcs_jobs, args.vivado_jobs,
                    root / 'shared_compile', gate_cache[arm], gated_snapshot_only=True,
                    full_saif=args.full_saif, vectors_root=out / tag / 'vectors')
                row = compare(bits, arm, block, areas[arm], profile_rows(power / 'groups_power.csv'),
                              args.full_saif)
                save_csv(power / 'vs_gate_off.csv', [row])
                result.append(row)
                print(f"{tag} {arm}: {row['on_gops']:.3f} GOPS, "
                      f"{row['on_mean_core_dynamic_w']:.4f} W, {row['on_core_dynamic_energy_mj']:.4f} mJ",
                      flush=True)
    tmp_csv = out / 'block_comparison.tmp'
    save_csv(tmp_csv, result)
    tmp_csv.replace(out / 'block_comparison.csv')
    print(out / 'block_comparison.csv', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--samples', type=Path, default=REPO_ROOT / 'pi05_phaseq_gemm_samples.zip')
    parser.add_argument('--route-root', type=Path, default=ROUTE)
    parser.add_argument('--out', type=Path, default=DEFAULT_OUT)
    parser.add_argument('--vcs-jobs', type=int, default=4)
    parser.add_argument('--vivado-jobs', type=int, default=2)
    parser.add_argument('--full-saif', action='store_true', help='capture every tile at gate level')
    args = parser.parse_args()
    if min(args.vcs_jobs, args.vivado_jobs) < 1:
        parser.error('job counts must be positive')
    out = args.out.resolve()
    out.mkdir(exist_ok=True, parents=True)
    with (out / '.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        run(args, out)


if __name__ == '__main__':
    main()
