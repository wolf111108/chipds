"""Post-route 200 MHz gate-level SAIF power and energy evaluation for 10x256 pi05."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import csv
import json
import math
import os
import re
import shutil
import subprocess
import tempfile
import threading
from pathlib import Path
import sys

import numpy as np

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_DIR.parents[1]
sys.path.insert(0, str(SCRIPT_DIR))
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from block_runner import PROFILES, write_json
from component_power import INSTANCES
from fixture import wire_registered_netlist, write_adapter
from pi05_block import COLS, DEFAULT_PREFIX, HEADS, LAYERS, ROWS, generate
from replay_lib import CLOCK_PERIOD_NS, SOFT16_DIR as HERE, atomic_json, command, compile_rtl_pair, digest, plusargs, run_rtl_trace, save_csv
from run import ROOT, matrix
from saif_power_lib import COMPONENT_ORDER, compile_gate_pair, parse_components, prefix_issues, reconstruct_differential, run_single_gate_power, slice_pair_tiles
from vectors import LANES, fused_entry, output_slices, prepare

DEFAULT_SERIAL_DCP = ROOT / 'build/registered-serial-10x256-af5acbf/v2_resident_registered_routed.dcp'
DEFAULT_SNAPSHOT_DCP = ROOT / 'build/registered-snapshot-10x256-af5acbf/v2_resident_registered_routed.dcp'
ARCHIVED_WORKLOAD = EXP_DIR / 'evidence/pi05_bg50_mqa_10x256_af5acbf/workload.json'
STEPS = 10
FULL_CYCLE_LIMIT = 65000
CALIBRATION_CASES = {('qkv_proj', 256)}


def run_pi05_power(out: Path, serial_dcp: Path, snapshot_dcp: Path, prefix: int, seed: int,
                   rate: int, vcs_jobs: int, vivado_jobs: int):
    serial_dcp = serial_dcp.resolve(strict=True)
    snapshot_dcp = snapshot_dcp.resolve(strict=True)
    vivado_root = Path(os.environ['XILINX_VIVADO']).resolve(strict=True)
    vivado_bin = vivado_root / 'bin/vivado'

    out.mkdir(parents=True, exist_ok=True)
    source = out / 'inputs'
    if not (source / 'manifest.json').is_file():
        if source.exists():
            shutil.rmtree(source)
        manifest = generate(source, prefix, seed)
    else:
        manifest = json.loads((source / 'manifest.json').read_text())
    manifest_sha = digest(source / 'manifest.json')
    if ARCHIVED_WORKLOAD.is_file() and prefix == DEFAULT_PREFIX and seed == 20261203:
        expected_sha = json.loads(ARCHIVED_WORKLOAD.read_text())['manifest_sha256']
        if manifest_sha != expected_sha:
            raise ValueError(f'manifest_sha256 {manifest_sha} != archived {expected_sha}')

    shm_base = Path('/dev/shm') if Path('/dev/shm').is_dir() else Path('/tmp')
    shm_root = Path(tempfile.mkdtemp(prefix='chipds_pi05_pwr_', dir=shm_base))
    try:
        print('[1/4] Preparing operand vectors and compiling RTL binaries...', flush=True)
        rtl_exes = compile_rtl_pair(out)
        jobs_map, records = manifest['jobs'], manifest['operators']
        rtl_records = []
        gate_tasks = []
        plan_map = {}

        for job, keys in jobs_map.items():
            sources = [records[key] for key in keys]
            entry = fused_entry(job, sources, p=ROWS) if len(sources) > 1 else sources[0]
            layout = {'qk': 'serial', 'pv': 'paired'}.get(entry['operator'], 'w4')
            op_dir = out / 'vectors' / job
            groups_file = op_dir / 'groups.json'
            if not groups_file.is_file():
                if op_dir.exists():
                    shutil.rmtree(op_dir)
                groups = prepare(source, op_dir, entry, paired=(layout == 'paired'),
                                 members=sources, p=ROWS, c=COLS)
                write_json(groups_file, groups)
            else:
                groups = json.loads(groups_file.read_text())

            for group in groups:
                k = group['k']
                tiles = group['tiles']
                vec_dir = op_dir / f'k{k}'
                for profile in PROFILES:
                    optimized = profile == PROFILES[2]
                    skip = int(profile != PROFILES[0])
                    reuse = group['reuse_tiles'] if optimized else 1
                    expect_issues = group['skip_issues' if skip else 'dense_issues']
                    rtl_work = out / 'rtl' / job / f'k{k}' / profile
                    full_rtl = run_rtl_trace(
                        rtl_exes[optimized], vec_dir, rtl_work, tiles, skip, expect_issues,
                        rate, k, reuse, pv_windows=False)
                    rtl_records.append(dict(
                        operator=job, profile=profile, rhs_layout=layout,
                        m=entry['m'], op_k=entry['k'], n=entry['n'], rhs_bits=entry['rhs_bits'],
                        logical_macs=entry['m'] * entry['k'] * entry['n'],
                        k=k, tiles=tiles, reuse_tiles=reuse,
                        dense_issues=group['dense_issues'], skip_issues=group['skip_issues'],
                        mapped_slots=group['skip_mapped_slots' if skip else 'dense_mapped_slots'],
                        **{key_: full_rtl[key_] for key_ in (
                            'cycles', 'issues', 'compute_cycles', 'drain_cycles',
                            'compute_drain_overlap', 'load_only_cycles', 'control_cycles',
                            'load_compute_overlap', 'load_drain_overlap',
                            'ia_writes', 'weight_writes', 'ia_bytes', 'weight_bytes')}
                    ))

                    pair = slice_pair_tiles(tiles, reuse)
                    use_full = (full_rtl['cycles'] <= FULL_CYCLE_LIMIT) or (pair is None)
                    case_key = (job, k, profile)
                    power_base = out / 'gate' / job / f'k{k}' / profile

                    def make_slice_task(label, sub_tiles):
                        sub_issues = prefix_issues(vec_dir / 'act.mem', k, sub_tiles, skip, ROWS)
                        sub_rtl = run_rtl_trace(
                            rtl_exes[optimized], vec_dir, rtl_work / label,
                            sub_tiles, skip, sub_issues, rate, k, reuse, pv_windows=False)
                        tid = f'{job}_k{k}_{profile}_{label}'
                        return dict(
                            id=tid, dest=power_base / label, snapshot=optimized,
                            vec_dir=vec_dir, tiles=sub_tiles, skip=skip, issues=sub_issues,
                            rate=rate, k=k, reuse=reuse, cycles=sub_rtl['cycles'],
                            rtl_metrics_raw=sub_rtl['metrics_raw'])

                    if use_full:
                        tid = f'{job}_k{k}_{profile}_full'
                        full_task = dict(
                            id=tid, dest=power_base / 'full', snapshot=optimized,
                            vec_dir=vec_dir, tiles=tiles, skip=skip, issues=expect_issues,
                            rate=rate, k=k, reuse=reuse, cycles=full_rtl['cycles'],
                            rtl_metrics_raw=full_rtl['metrics_raw'])
                        gate_tasks.append(full_task)
                        entry_plan = dict(method='full', full_id=tid, full_rtl=full_rtl)
                        if (job, k) in CALIBRATION_CASES and pair is not None:
                            t_short = make_slice_task(f'cal_s{pair[0]}', pair[0])
                            t_long = make_slice_task(f'cal_l{pair[1]}', pair[1])
                            gate_tasks.extend([t_short, t_long])
                            entry_plan['cal_short_id'] = t_short['id']
                            entry_plan['cal_long_id'] = t_long['id']
                            entry_plan['cal_pair'] = pair
                        plan_map[case_key] = entry_plan
                    else:
                        t_short = make_slice_task(f's{pair[0]}', pair[0])
                        t_long = make_slice_task(f'l{pair[1]}', pair[1])
                        gate_tasks.extend([t_short, t_long])
                        plan_map[case_key] = dict(
                            method='exact_differential',
                            short_id=t_short['id'], long_id=t_long['id'],
                            pair=pair, full_rtl=full_rtl)

        save_csv(out / 'rtl_groups.csv', rtl_records)
        print(f'[2/4] Compiling post-route gate-level VCS binaries (serial & snapshot)...', flush=True)
        dcps = {False: serial_dcp, True: snapshot_dcp}
        gate_exes = compile_gate_pair(out, serial_dcp, snapshot_dcp, vivado_root, shm_root)

        # Longest-processing-time-first scheduling minimizes tail wall-clock time.
        gate_tasks.sort(key=lambda t: t['cycles'], reverse=True)
        total_gate_cycles = sum(t['cycles'] for t in gate_tasks)
        print(f'[3/4] Running {len(gate_tasks)} gate-level SAIF + Vivado power jobs '
              f'({total_gate_cycles:,} gate cycles, vcs_jobs={vcs_jobs}, vivado_jobs={vivado_jobs})...',
              flush=True)

        vivado_sem = threading.Semaphore(vivado_jobs)
        task_results = {}
        with ThreadPoolExecutor(max_workers=vcs_jobs) as pool:
            futures = {
                pool.submit(run_single_gate_power, task, gate_exes, dcps, vivado_bin, shm_root, vivado_sem): task
                for task in gate_tasks
            }
            for fut in as_completed(futures):
                res = fut.result()
                task_results[res['id']] = res

        print('[4/4] Aggregating group, operator, component and block energy reports...', flush=True)
        group_rows = []
        calibrations = []
        group_comp_uj = {}

        for rec in rtl_records:
            case_key = (rec['operator'], rec['k'], rec['profile'])
            plan = plan_map[case_key]
            cycles = rec['cycles']
            duration_us = cycles * CLOCK_PERIOD_NS / 1000.0
            if plan['method'] == 'full':
                obs = task_results[plan['full_id']]
                w_core = obs['u_dut_dynamic_w']
                e_core_uj = obs['core_dynamic_energy_uj']
                w_dev_dyn = obs['device_dynamic_w']
                w_static = obs['device_static_w']
                w_total = obs['total_on_chip_w']
                e_total_uj = obs['total_on_chip_energy_uj']
                match_pct = obs['match_pct']
                matched_nets = obs['matched_nets']
                total_nets = obs['total_nets']
                confidence = obs['confidence']
                comp_uj = obs['components_uj']
                slice_desc = f"full_{rec['tiles']}"
                if 'cal_short_id' in plan:
                    est = reconstruct_differential(
                        cycles, task_results[plan['cal_short_id']], task_results[plan['cal_long_id']])
                    err_pct = 100.0 * (est['core_dynamic_energy_uj'] / e_core_uj - 1.0)
                    calibrations.append(dict(
                        operator=rec['operator'], k=rec['k'], profile=rec['profile'],
                        tiles=rec['tiles'], short_tiles=plan['cal_pair'][0], long_tiles=plan['cal_pair'][1],
                        full_dynamic_w=w_core, diff_dynamic_w=est['u_dut_dynamic_w'],
                        steady_interior_w=est['steady_interior_dynamic_w'],
                        full_energy_uj=e_core_uj, diff_energy_uj=est['core_dynamic_energy_uj'],
                        energy_error_pct=err_pct,
                    ))
            else:
                est = reconstruct_differential(
                    cycles, task_results[plan['short_id']], task_results[plan['long_id']])
                w_core = est['u_dut_dynamic_w']
                e_core_uj = est['core_dynamic_energy_uj']
                w_dev_dyn = est['device_dynamic_w']
                w_static = est['device_static_w']
                w_total = est['total_on_chip_w']
                e_total_uj = est['total_on_chip_energy_uj']
                match_pct = est['match_pct']
                matched_nets = est['matched_nets']
                total_nets = est['total_nets']
                confidence = est['confidence']
                comp_uj = est['components_uj']
                slice_desc = f"diff_{plan['pair'][0]}_{plan['pair'][1]}"

            group_comp_uj[case_key] = comp_uj
            group_rows.append(dict(
                operator=rec['operator'],
                profile=rec['profile'],
                rhs_layout=rec['rhs_layout'],
                k=rec['k'],
                tiles=rec['tiles'],
                reuse_tiles=rec['reuse_tiles'],
                method=plan['method'],
                slice_spec=slice_desc,
                cycles=cycles,
                duration_us=duration_us,
                issues=rec['issues'],
                ia_bytes=rec['ia_bytes'],
                weight_bytes=rec['weight_bytes'],
                u_dut_dynamic_w=w_core,
                core_dynamic_energy_uj=e_core_uj,
                device_dynamic_w=w_dev_dyn,
                device_static_w=w_static,
                total_on_chip_w=w_total,
                total_on_chip_energy_uj=e_total_uj,
                match_pct=match_pct,
                matched_nets=matched_nets,
                total_nets=total_nets,
                confidence=confidence,
            ))

        save_csv(out / 'groups_power.csv', group_rows)
        if calibrations:
            save_csv(out / 'calibration.csv', calibrations)

        op_rows = []
        for job in jobs_map:
            for profile in PROFILES:
                parts = [g for g in group_rows if g['operator'] == job and g['profile'] == profile]
                rtl_parts = [r for r in rtl_records if r['operator'] == job and r['profile'] == profile]
                macs = rtl_parts[0]['logical_macs']
                ops = 2 * macs
                cycles = sum(p['cycles'] for p in parts)
                ns = cycles * CLOCK_PERIOD_NS
                latency_ms = ns / 1e6
                gops = ops / ns
                e_core_uj = sum(p['core_dynamic_energy_uj'] for p in parts)
                e_total_uj = sum(p['total_on_chip_energy_uj'] for p in parts)
                mean_core_w = e_core_uj / (latency_ms * 1000.0)
                mean_total_w = e_total_uj / (latency_ms * 1000.0)
                ia_bytes = sum(p['ia_bytes'] for p in parts)
                weight_bytes = sum(p['weight_bytes'] for p in parts)
                op_rows.append(dict(
                    operator=job,
                    profile=profile,
                    m=rtl_parts[0]['m'],
                    k=rtl_parts[0]['op_k'],
                    n=rtl_parts[0]['n'],
                    rhs_bits=rtl_parts[0]['rhs_bits'],
                    rhs_layout=rtl_parts[0]['rhs_layout'],
                    logical_macs=macs,
                    cycles=cycles,
                    latency_ms=latency_ms,
                    gops=gops,
                    ia_bytes=ia_bytes,
                    weight_bytes=weight_bytes,
                    mean_core_dynamic_w=mean_core_w,
                    core_dynamic_energy_uj=e_core_uj,
                    core_gops_per_w=gops / mean_core_w,
                    mean_total_on_chip_w=mean_total_w,
                    total_on_chip_energy_uj=e_total_uj,
                    on_chip_gops_per_w=gops / mean_total_w,
                ))
        for job in jobs_map:
            dense_e = next(r['core_dynamic_energy_uj'] for r in op_rows
                           if r['operator'] == job and r['profile'] == PROFILES[0])
            for r in op_rows:
                if r['operator'] == job:
                    r['core_energy_reduction_pct_vs_dense'] = 100.0 * (1.0 - r['core_dynamic_energy_uj'] / dense_e)
        save_csv(out / 'operators_power.csv', op_rows)

        block_rows = []
        for profile in PROFILES:
            ops_p = [r for r in op_rows if r['profile'] == profile]
            grps_p = [g for g in group_rows if g['profile'] == profile]
            cycles = sum(r['cycles'] for r in ops_p)
            macs = sum(r['logical_macs'] for r in ops_p)
            if macs != manifest['logical_macs']:
                raise ValueError(f'{profile}: MAC mismatch {macs}')
            ns = cycles * CLOCK_PERIOD_NS
            latency_ms = ns / 1e6
            gops = 2 * macs / ns
            e_core_uj = sum(r['core_dynamic_energy_uj'] for r in ops_p)
            e_total_uj = sum(r['total_on_chip_energy_uj'] for r in ops_p)
            mean_core_w = e_core_uj / (latency_ms * 1000.0)
            mean_total_w = e_total_uj / (latency_ms * 1000.0)
            ia_bytes = sum(r['ia_bytes'] for r in ops_p)
            weight_bytes = sum(r['weight_bytes'] for r in ops_p)
            block_rows.append(dict(
                profile=profile,
                checkpoint=snapshot_dcp.name if profile == PROFILES[2] else serial_dcp.name,
                checkpoint_dir=snapshot_dcp.parent.name if profile == PROFILES[2] else serial_dcp.parent.name,
                array_rows=ROWS,
                array_cols=COLS,
                clock_mhz=1000.0 / CLOCK_PERIOD_NS,
                input_gbps=rate,
                block_macs=macs,
                block_cycles=cycles,
                block_latency_ms=latency_ms,
                gops=gops,
                ia_bytes=ia_bytes,
                weight_bytes=weight_bytes,
                off_chip_input_bytes=ia_bytes + weight_bytes,
                mean_core_dynamic_w=mean_core_w,
                core_dynamic_energy_mj=e_core_uj / 1000.0,
                core_gops_per_w=gops / mean_core_w,
                mean_total_on_chip_w=mean_total_w,
                total_on_chip_energy_mj=e_total_uj / 1000.0,
                on_chip_gops_per_w=gops / mean_total_w,
                min_saif_match_pct=min(g['match_pct'] for g in grps_p),
                layers=LAYERS,
                denoise_steps=STEPS,
                diffusion_18x10_core_energy_mj=(e_core_uj / 1000.0) * LAYERS * STEPS,
                diffusion_18x10_on_chip_energy_mj=(e_total_uj / 1000.0) * LAYERS * STEPS,
            ))
        dense_blk = block_rows[0]
        skip_blk = block_rows[1]
        for row in block_rows:
            row['speedup_vs_dense'] = dense_blk['block_cycles'] / row['block_cycles']
            row['speedup_vs_skip_l64'] = skip_blk['block_cycles'] / row['block_cycles']
            row['core_energy_saving_pct_vs_dense'] = 100.0 * (
                1.0 - row['core_dynamic_energy_mj'] / dense_blk['core_dynamic_energy_mj'])
            row['on_chip_energy_saving_pct_vs_dense'] = 100.0 * (
                1.0 - row['total_on_chip_energy_mj'] / dense_blk['total_on_chip_energy_mj'])
            row['core_efficiency_gain_vs_dense'] = row['core_gops_per_w'] / dense_blk['core_gops_per_w']
        save_csv(out / 'block_power.csv', block_rows)

        comp_rows = []
        for comp_name in COMPONENT_ORDER:
            row = dict(component=comp_name)
            for profile in PROFILES:
                blk = next(b for b in block_rows if b['profile'] == profile)
                dur_us = blk['block_latency_ms'] * 1000.0
                e_uj = sum(group_comp_uj[(g['operator'], g['k'], profile)][comp_name]
                           for g in group_rows if g['profile'] == profile)
                w_mean = e_uj / dur_us
                total_e_uj = blk['core_dynamic_energy_mj'] * 1000.0
                row[f'{profile}_w'] = w_mean
                row[f'{profile}_pct'] = 100.0 * e_uj / total_e_uj
                row[f'{profile}_mj'] = e_uj / 1000.0
            row['energy_saved_skip_vs_dense_mj'] = row['dense_l64_mj'] - row['skip_l64_mj']
            row['energy_saved_full_vs_dense_mj'] = row['dense_l64_mj'] - row['skip_l64_snapshot_reuse_mj']
            comp_rows.append(row)
        save_csv(out / 'component_power.csv', comp_rows)

        summary_payload = dict(
            manifest_sha256=manifest_sha,
            serial_dcp=str(serial_dcp),
            serial_dcp_sha256=digest(serial_dcp),
            snapshot_dcp=str(snapshot_dcp),
            snapshot_dcp_sha256=digest(snapshot_dcp),
            clock_ns=CLOCK_PERIOD_NS,
            input_gbps=rate,
            array=[ROWS, COLS],
            logical_macs=manifest['logical_macs'],
            full_cycle_limit=FULL_CYCLE_LIMIT,
            total_gate_jobs=len(gate_tasks),
            total_gate_cycles_simulated=total_gate_cycles,
            calibrations=calibrations,
            block=block_rows,
            components=comp_rows,
        )
        atomic_json(out / 'energy_summary.json', summary_payload)
        for row in block_rows:
            print(f"{row['profile']}: {row['block_cycles']:,} cyc ({row['block_latency_ms']:.3f} ms), "
                  f"u_dut={row['mean_core_dynamic_w']:.3f} W, E_core={row['core_dynamic_energy_mj']:.4f} mJ, "
                  f"{row['core_gops_per_w']:.2f} GOPS/W (on-chip {row['on_chip_gops_per_w']:.2f} GOPS/W)",
                  flush=True)
    finally:
        shutil.rmtree(shm_root, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, required=True, help='output directory')
    parser.add_argument('--serial-dcp', type=Path, default=DEFAULT_SERIAL_DCP)
    parser.add_argument('--snapshot-dcp', type=Path, default=DEFAULT_SNAPSHOT_DCP)
    parser.add_argument('--prefix-tokens', type=int, default=DEFAULT_PREFIX)
    parser.add_argument('--seed', type=int, default=20261203)
    parser.add_argument('--gbps', type=int, default=16)
    parser.add_argument('--vcs-jobs', type=int, default=8)
    parser.add_argument('--vivado-jobs', type=int, default=4)
    args = parser.parse_args()
    run_pi05_power(args.out.resolve(), args.serial_dcp, args.snapshot_dcp,
                   args.prefix_tokens, args.seed, args.gbps, args.vcs_jobs, args.vivado_jobs)


if __name__ == '__main__':
    main()
