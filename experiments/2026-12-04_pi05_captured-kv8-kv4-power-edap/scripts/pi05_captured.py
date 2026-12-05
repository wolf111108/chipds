"""Run 10x256 VCS RTL replay and post-route 200 MHz SAIF power on captured pi05 samples (INT8 & INT4 KV)."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import copy
import json
import os
import shutil
import tempfile
import threading
import zipfile
from pathlib import Path
import sys

import numpy as np

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from block_runner import PROFILES, report_block, run_operator, write_json
from replay_lib import (CLOCK_PERIOD_NS, ROOT, atomic_json, compile_rtl_pair,
                        digest, run_rtl_trace, save_csv)
from saif_power_lib import (COMPONENT_ORDER, compile_gate_pair, prefix_issues,
                            reconstruct_differential, run_single_gate_power, slice_pair_tiles)
from vectors import LANES, LINEAR_GROUPS, fused_entry, load_capture, output_slices, pack_skip_rates, prepare

ROWS, COLS = 10, 256
HEADS, LAYERS, STEPS = 8, 18, 10
FULL_CYCLE_LIMIT = 65000
CALIBRATION_CASES = {('qkv_proj', 256)}
DEFAULT_SERIAL_DCP = ROOT / 'build/registered-serial-10x256-af5acbf/v2_resident_registered_routed.dcp'
DEFAULT_SNAPSHOT_DCP = ROOT / 'build/registered-snapshot-10x256-af5acbf/v2_resident_registered_routed.dcp'


def quantize_int8_to_int4_symmetric_per_col(b_kn: np.ndarray) -> np.ndarray:
    """Scheme A: per-column symmetric scaling of signed INT8 RHS into signed W4 [-8, 7]."""
    if b_kn.dtype != np.int8 or b_kn.ndim != 2:
        raise ValueError(f'expected 2D int8 RHS tensor, got {b_kn.shape} {b_kn.dtype}')
    bf = b_kn.astype(np.float32)
    pos_scale = np.max(bf, axis=0, keepdims=True) / 7.0
    neg_scale = -np.min(bf, axis=0, keepdims=True) / 8.0
    scale = np.maximum(pos_scale, neg_scale)
    scale = np.where(scale > 0.0, scale, 1.0)
    q = np.clip(np.round(bf / scale), -8, 7).astype(np.int8)
    return np.ascontiguousarray(q)


def extract_expert_dir(samples_path: Path, scratch_root: Path) -> Path:
    """Resolve either an extracted expert directory or extract candidates/expert from a zip."""
    samples_path = samples_path.resolve(strict=True)
    if samples_path.is_dir():
        if (samples_path / 'manifest.json').is_file():
            return samples_path
        candidate = samples_path / 'candidates/expert'
        if (candidate / 'manifest.json').is_file():
            return candidate
        raise ValueError(f'no manifest.json found in {samples_path}')

    dest = scratch_root / 'extracted_expert'
    dest.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(samples_path, 'r') as zf:
        manifests = [n for n in zf.namelist()
                     if n.endswith('expert/manifest.json') or n == 'manifest.json']
        if not manifests:
            raise ValueError(f'no expert/manifest.json found inside {samples_path}')
        manifest_entry = sorted(manifests, key=len)[0]
        prefix = manifest_entry[:-len('manifest.json')]
        for member in zf.namelist():
            if member.startswith(prefix) and not member.endswith('/'):
                rel = Path(member[len(prefix):])
                if '..' in rel.parts:
                    raise ValueError(f'unsafe zip path: {member}')
                target = dest / rel
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(zf.read(member))
    return dest


def normalize_captured_dataset(raw_expert_dir: Path, out_inputs_dir: Path, *, kv_bits: int = 8):
    """Normalize a Phase Q expert capture into a canonical 10x256 MQA block dataset."""
    if kv_bits not in (4, 8):
        raise ValueError(f'kv_bits must be 4 or 8, got {kv_bits}')
    if out_inputs_dir.exists():
        shutil.rmtree(out_inputs_dir)
    out_inputs_dir.mkdir(parents=True)

    raw_manifest = json.loads((raw_expert_dir / 'manifest.json').read_text())
    raw_ops = raw_manifest['operators']
    if isinstance(raw_ops, dict):
        op_items = list(raw_ops.values())
    elif isinstance(raw_ops, list):
        op_items = raw_ops
    else:
        raise ValueError('unsupported operators container in manifest.json')

    by_op = {}
    for item in op_items:
        by_op.setdefault(item['operator'], []).append(copy.deepcopy(item))

    records = {}
    jobs = {}

    def save_record(job_name, key, entry, a, b, bias, bits):
        a = np.ascontiguousarray(a, dtype=np.int8)
        b = np.ascontiguousarray(b, dtype=np.int8)
        bias = np.ascontiguousarray(bias, dtype=np.int32)
        normal = a.astype(np.int32) @ np.asfortranarray(b, dtype=np.int32) + bias
        fname = f'{key}.npz'
        fpath = out_inputs_dir / fname
        np.savez(fpath, a_mk=a, b_kn=b, rhs_bits=np.int8(bits), bias_i32=bias, normal_i32=normal)
        rec = copy.deepcopy(entry)
        rec.update(
            m=int(a.shape[0]),
            k=int(a.shape[1]),
            n=int(b.shape[1]),
            rhs_bits=int(bits),
            file=fname,
            sha256=digest(fpath),
            sample_lhs_skip=pack_skip_rates(a, 8),
            lhs_p10_skip=pack_skip_rates(a, ROWS),
            rhs_n10_skip=pack_skip_rates(b.T, ROWS, bits),
        )
        records[key] = rec
        jobs.setdefault(job_name, []).append(key)

    def add_single_linear(job_name, op_name):
        entries = by_op[op_name]
        if len(entries) != 1:
            raise ValueError(f'expected 1 capture for {op_name}, found {len(entries)}')
        ent = entries[0]
        a, b, bias, normal = load_capture(raw_expert_dir, ent)
        np.testing.assert_array_equal(a.astype(np.int32) @ b.astype(np.int32) + bias, normal)
        ent['lhs_shape'] = [1, int(a.shape[0]), int(a.shape[1])]
        save_record(job_name, op_name, ent, a, b, bias, int(ent['rhs_bits']))

    def add_attention(op_name):
        entries = by_op[op_name]
        target_bits = kv_bits
        if len(entries) > 1:
            entries = sorted(entries, key=lambda e: int(e.get('head', 0)))
            q_heads = len(entries)
            for idx, ent in enumerate(entries):
                a, b, bias, normal = load_capture(raw_expert_dir, ent)
                np.testing.assert_array_equal(a.astype(np.int32) @ b.astype(np.int32) + bias, normal)
                if target_bits == 4 and int(ent['rhs_bits']) == 8:
                    b = quantize_int8_to_int4_symmetric_per_col(b)
                ent['head'] = idx
                ent['lhs_shape'] = [1, 1, int(a.shape[0]), int(a.shape[1])]
                save_record(op_name, f'{op_name}.h{idx}', ent, a, b, bias, target_bits)
            return q_heads, 'all_captured_query_heads_rtl_shared_kv'
        else:
            ent = entries[0]
            a, b, bias, normal = load_capture(raw_expert_dir, ent)
            np.testing.assert_array_equal(a.astype(np.int32) @ b.astype(np.int32) + bias, normal)
            lhs_shape = ent.get('lhs_shape', [1, HEADS, int(a.shape[0]), int(a.shape[1])])
            q_heads = int(lhs_shape[1]) if len(lhs_shape) == 4 else HEADS
            if int(a.shape[0]) % ROWS != 0:
                raise ValueError(f'{op_name}: m={a.shape[0]} must be a multiple of P={ROWS} for MQA row fusion')
            if target_bits == 4 and int(ent['rhs_bits']) == 8:
                b = quantize_int8_to_int4_symmetric_per_col(b)
            # Replicate sampled query head across q_heads so MQA shared-KV reuse (M=q_heads*m)
            # executes with exact per-head P=10 BG packs and single stationary KV load.
            for h in range(q_heads):
                hent = copy.deepcopy(ent)
                hent['head'] = h
                hent['lhs_shape'] = [1, 1, int(a.shape[0]), int(a.shape[1])]
                save_record(op_name, f'{op_name}.h{h}', hent, a, b, bias, target_bits)
            return q_heads, 'head0_replicated_mqa_shared_kv_rtl'

    if 'attn_mod' in by_op:
        add_single_linear('attn_mod', 'attn_mod')
    for proj in LINEAR_GROUPS['qkv_proj']:
        if proj in by_op:
            add_single_linear('qkv_proj', proj)
    q_heads_qk, attn_method = add_attention('qk')
    q_heads_pv, _ = add_attention('pv')
    if q_heads_qk != q_heads_pv:
        raise ValueError(f'mismatched query head counts: qk={q_heads_qk}, pv={q_heads_pv}')
    if 'o_proj' in by_op:
        add_single_linear('o_proj', 'o_proj')
    if 'ffn_mod' in by_op:
        add_single_linear('ffn_mod', 'ffn_mod')
    for proj in LINEAR_GROUPS['gate_up_proj']:
        if proj in by_op:
            add_single_linear('gate_up_proj', proj)
    if 'down_proj' in by_op:
        add_single_linear('down_proj', 'down_proj')

    logical_macs = sum(r['m'] * r['k'] * r['n'] for r in records.values())
    layers = int(raw_manifest.get('layers', LAYERS))
    sampled_block = int(raw_manifest.get('block', 0))
    manifest = dict(
        input_kind=f'captured_pi05_kv_int{kv_bits}',
        source_manifest_sha256=digest(raw_expert_dir / 'manifest.json'),
        kv_bits=kv_bits,
        kv_quant_scheme='original_int8' if kv_bits == 8 else 'scheme_a_per_col_symmetric_int4',
        block=sampled_block,
        layers=layers,
        query_heads=q_heads_qk,
        kv_heads=1,
        attention_method=attn_method,
        logical_macs=logical_macs,
        operators=records,
        jobs=jobs,
    )
    write_json(out_inputs_dir / 'manifest.json', manifest)
    return manifest


def run_vcs_rtl_suite(inputs_dir: Path, rtl_out: Path, rate: int, sim: str = 'vcs'):
    """Run the standard 3-profile VCS RTL block evaluation (matching pi05_block.py)."""
    if rtl_out.exists():
        shutil.rmtree(rtl_out)
    rtl_out.mkdir(parents=True)
    manifest = json.loads((inputs_dir / 'manifest.json').read_text())
    jobs, records = manifest['jobs'], manifest['operators']
    kv_bits = manifest['kv_bits']
    pv_layout = 'paired' if kv_bits == 8 else 'w4'
    work = dict(
        manifest_sha256=digest(inputs_dir / 'manifest.json'),
        source_manifest_sha256=manifest['source_manifest_sha256'],
        input_kind=manifest['input_kind'],
        kv_bits=kv_bits,
        kv_quant_scheme=manifest['kv_quant_scheme'],
        logical_macs=manifest['logical_macs'],
        attention_method=manifest['attention_method'],
        array_rows=ROWS,
        array_cols=COLS,
        profiles=PROFILES,
        input_gbps=rate,
        clock_ns=CLOCK_PERIOD_NS,
        drain_lanes=LANES,
        sim=sim,
        pv_layout=pv_layout,
        linear_layout='fused',
        output_slices={job: list(output_slices([records[k] for k in keys])) for job, keys in jobs.items()},
    )
    write_json(rtl_out / 'workload.json', work)
    runs, groups, operators = {}, [], []
    for job, keys in jobs.items():
        sources = [records[k] for k in keys]
        entry = fused_entry(job, sources, p=ROWS) if len(sources) > 1 else sources[0]
        if entry['rhs_bits'] == 4:
            layout = 'w4'
        else:
            layout = 'paired' if entry['operator'] == 'pv' else 'serial'
        print(f"[RTL kv_int{kv_bits}] {job}: M,K,N={entry['m']},{entry['k']},{entry['n']} "
              f"(rhs_bits={entry['rhs_bits']}, layout={layout})", flush=True)
        parts, rows = run_operator(rtl_out, inputs_dir, rtl_out / job, entry, sources, job, layout,
                                   PROFILES, rate, sim, ROWS, COLS, runs, False)
        for r in rows:
            r['operator'] = job
        groups.extend(parts)
        operators.extend(rows)
        save_csv(rtl_out / 'groups.csv', groups)
        save_csv(rtl_out / 'operators.csv', operators)
    for profile in PROFILES:
        measured = sum(r['logical_macs'] for r in operators if r['profile'] == profile)
        if measured != manifest['logical_macs']:
            raise ValueError(f'{profile}: replayed {measured} MACs != {manifest["logical_macs"]}')
    report_block(rtl_out, operators, manifest['block'], rate, True, ROWS, COLS,
                 expected_jobs=set(jobs), attention_heads=manifest['query_heads'],
                 attention_method=manifest['attention_method'], layers=manifest['layers'])


def _task_input_fingerprint(task):
    vec_dir: Path = task['vec_dir']
    w_name = 'resident_w.mem' if task['reuse'] > 1 else 'weight.mem'
    return dict(
        snapshot=task['snapshot'],
        tiles=task['tiles'],
        skip=task['skip'],
        issues=task['issues'],
        rate=task['rate'],
        k=task['k'],
        reuse=task['reuse'],
        rtl_metrics_raw=task['rtl_metrics_raw'],
        act_sha256=digest(vec_dir / 'act.mem'),
        weight_sha256=digest(vec_dir / w_name),
        plane_sha256=digest(vec_dir / 'plane.mem'),
    )


def run_power_on_prepared_inputs(inputs_dir: Path, out: Path, serial_dcp, snapshot_dcp: Path,
                                 rate: int, vcs_jobs: int, vivado_jobs: int, shared_compile_dir: Path,
                                 gate_cache: dict = None, *, gated_snapshot_only=False, full_saif=False,
                                 vectors_root=None):
    """Run post-route 200 MHz gate-level SAIF + Vivado power evaluation on normalized inputs."""
    profiles = (PROFILES[2],) if gated_snapshot_only else PROFILES
    serial_dcp = None if gated_snapshot_only else serial_dcp.resolve(strict=True)
    snapshot_dcp = snapshot_dcp.resolve(strict=True)
    vivado_root = Path(os.environ['XILINX_VIVADO']).resolve(strict=True)
    vivado_bin = vivado_root / 'bin/vivado'
    manifest = json.loads((inputs_dir / 'manifest.json').read_text())
    manifest_sha = digest(inputs_dir / 'manifest.json')
    kv_bits = manifest['kv_bits']

    out.mkdir(parents=True, exist_ok=True)
    shm_base = Path('/dev/shm') if Path('/dev/shm').is_dir() else Path('/tmp')
    shm_root = Path(tempfile.mkdtemp(prefix=f'chipds_cap_kv{kv_bits}_', dir=shm_base))
    try:
        rtl_exes = compile_rtl_pair(shared_compile_dir, row_zero_gate=gated_snapshot_only,
                                    snapshots=(True,) if gated_snapshot_only else (False, True))
        gate_exes = compile_gate_pair(shared_compile_dir, serial_dcp, snapshot_dcp, vivado_root, shm_root)
        dcps = {False: serial_dcp, True: snapshot_dcp}

        jobs_map, records = manifest['jobs'], manifest['operators']
        rtl_records = []
        gate_tasks = []
        plan_map = {}

        for job, keys in jobs_map.items():
            sources = [records[k] for k in keys]
            entry = fused_entry(job, sources, p=ROWS) if len(sources) > 1 else sources[0]
            if entry['rhs_bits'] == 4:
                layout = 'w4'
            else:
                layout = 'paired' if entry['operator'] == 'pv' else 'serial'
            op_dir = (vectors_root or out / 'vectors') / job
            groups_file = op_dir / 'groups.json'
            if not groups_file.is_file():
                if op_dir.exists():
                    shutil.rmtree(op_dir)
                groups = prepare(inputs_dir, op_dir, entry, paired=(layout == 'paired'),
                                 members=sources, p=ROWS, c=COLS)
                write_json(groups_file, groups)
            else:
                groups = json.loads(groups_file.read_text())

            for group in groups:
                k = group['k']
                tiles = group['tiles']
                vec_dir = op_dir / f'k{k}'
                for profile in profiles:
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
                    use_full = full_saif or (full_rtl['cycles'] <= FULL_CYCLE_LIMIT) or (pair is None)
                    case_key = (job, k, profile)
                    power_base = out / 'gate' / job / f'k{k}' / profile

                    def make_slice_task(label, sub_tiles):
                        sub_issues = prefix_issues(vec_dir / 'act.mem', k, sub_tiles, skip, ROWS)
                        sub_rtl = run_rtl_trace(
                            rtl_exes[optimized], vec_dir, rtl_work / label,
                            sub_tiles, skip, sub_issues, rate, k, reuse, pv_windows=False)
                        tid = f'kv{kv_bits}_{job}_k{k}_{profile}_{label}'
                        return dict(
                            id=tid, dest=power_base / label, snapshot=optimized,
                            vec_dir=vec_dir, tiles=sub_tiles, skip=skip, issues=sub_issues,
                            rate=rate, k=k, reuse=reuse, cycles=sub_rtl['cycles'],
                            rtl_metrics_raw=sub_rtl['metrics_raw'])

                    if use_full:
                        tid = f'kv{kv_bits}_{job}_k{k}_{profile}_full'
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
        gate_tasks.sort(key=lambda t: t['cycles'], reverse=True)

        task_results = {}
        pending_tasks = []
        if gate_cache is not None:
            for task in gate_tasks:
                fp = json.dumps(_task_input_fingerprint(task), sort_keys=True)
                task['_fp'] = fp
                if fp in gate_cache:
                    src_dest, cached_res = gate_cache[fp]
                    dest = task['dest']
                    dest.mkdir(parents=True, exist_ok=True)
                    for fname in ('power.rpt', 'device_power.rpt', 'summary.json', 'dynamic_w.txt',
                                  'metrics.txt', 'gate_sim.log', 'activity_bram.rpt',
                                  'activity_pe.rpt', 'activity_drain.rpt'):
                        if (src_dest / fname).is_file():
                            shutil.copy2(src_dest / fname, dest / fname)
                    reused = dict(cached_res, id=task['id'], reused_from=str(src_dest))
                    atomic_json(dest / 'done.json', reused)
                    task_results[task['id']] = reused
                    print(f"[REUSED IDENTICAL W4 LINEAR] {task['id']} <- {src_dest.parent.parent.parent.name}",
                          flush=True)
                else:
                    pending_tasks.append(task)
        else:
            pending_tasks = gate_tasks

        total_gate_cycles = sum(t['cycles'] for t in pending_tasks)
        print(f"[POWER kv_int{kv_bits}] Running {len(pending_tasks)}/{len(gate_tasks)} gate SAIF + Vivado jobs "
              f"({total_gate_cycles:,} gate cycles)...", flush=True)

        vivado_sem = threading.Semaphore(vivado_jobs)
        with ThreadPoolExecutor(max_workers=vcs_jobs) as pool:
            futures = {
                pool.submit(run_single_gate_power, task, gate_exes, dcps, vivado_bin, shm_root, vivado_sem): task
                for task in pending_tasks
            }
            for fut in as_completed(futures):
                task = futures[fut]
                res = fut.result()
                task_results[res['id']] = res
                if gate_cache is not None and '_fp' in task:
                    gate_cache[task['_fp']] = (task['dest'], res)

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
                operator=rec['operator'], profile=rec['profile'], rhs_layout=rec['rhs_layout'],
                k=rec['k'], tiles=rec['tiles'], reuse_tiles=rec['reuse_tiles'],
                method=plan['method'], slice_spec=slice_desc,
                cycles=cycles, duration_us=duration_us, issues=rec['issues'],
                ia_bytes=rec['ia_bytes'], weight_bytes=rec['weight_bytes'],
                u_dut_dynamic_w=w_core, core_dynamic_energy_uj=e_core_uj,
                device_dynamic_w=w_dev_dyn, device_static_w=w_static,
                total_on_chip_w=w_total, total_on_chip_energy_uj=e_total_uj,
                match_pct=match_pct, matched_nets=matched_nets,
                total_nets=total_nets, confidence=confidence,
            ))

        save_csv(out / 'groups_power.csv', group_rows)
        if calibrations:
            save_csv(out / 'calibration.csv', calibrations)

        op_rows = []
        for job in jobs_map:
            for profile in profiles:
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
                op_rows.append(dict(
                    operator=job, profile=profile,
                    m=rtl_parts[0]['m'], k=rtl_parts[0]['op_k'], n=rtl_parts[0]['n'],
                    rhs_bits=rtl_parts[0]['rhs_bits'], rhs_layout=rtl_parts[0]['rhs_layout'],
                    logical_macs=macs, cycles=cycles, latency_ms=latency_ms, gops=gops,
                    ia_bytes=sum(p['ia_bytes'] for p in parts),
                    weight_bytes=sum(p['weight_bytes'] for p in parts),
                    mean_core_dynamic_w=mean_core_w, core_dynamic_energy_uj=e_core_uj,
                    core_gops_per_w=gops / mean_core_w,
                    mean_total_on_chip_w=mean_total_w, total_on_chip_energy_uj=e_total_uj,
                    on_chip_gops_per_w=gops / mean_total_w,
                ))
        if not gated_snapshot_only:
            for job in jobs_map:
                dense_e = next(r['core_dynamic_energy_uj'] for r in op_rows
                               if r['operator'] == job and r['profile'] == PROFILES[0])
                for r in op_rows:
                    if r['operator'] == job:
                        r['core_energy_reduction_pct_vs_dense'] = 100.0 * (1.0 - r['core_dynamic_energy_uj'] / dense_e)
        save_csv(out / 'operators_power.csv', op_rows)

        layers = manifest['layers']
        block_rows = []
        for profile in profiles:
            ops_p = [r for r in op_rows if r['profile'] == profile]
            grps_p = [g for g in group_rows if g['profile'] == profile]
            cycles = sum(r['cycles'] for r in ops_p)
            macs = sum(r['logical_macs'] for r in ops_p)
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
                kv_bits=kv_bits,
                profile=profile,
                checkpoint_dir=snapshot_dcp.parent.name if profile == PROFILES[2] else serial_dcp.parent.name,
                array_rows=ROWS, array_cols=COLS, clock_mhz=1000.0 / CLOCK_PERIOD_NS,
                input_gbps=rate, block_macs=macs, block_cycles=cycles,
                block_latency_ms=latency_ms, gops=gops,
                ia_bytes=ia_bytes, weight_bytes=weight_bytes,
                off_chip_input_bytes=ia_bytes + weight_bytes,
                mean_core_dynamic_w=mean_core_w,
                core_dynamic_energy_mj=e_core_uj / 1000.0,
                core_gops_per_w=gops / mean_core_w,
                mean_total_on_chip_w=mean_total_w,
                total_on_chip_energy_mj=e_total_uj / 1000.0,
                on_chip_gops_per_w=gops / mean_total_w,
                min_saif_match_pct=min(g['match_pct'] for g in grps_p),
                layers=layers, denoise_steps=STEPS,
                diffusion_core_energy_mj=(e_core_uj / 1000.0) * layers * STEPS,
                diffusion_on_chip_energy_mj=(e_total_uj / 1000.0) * layers * STEPS,
            ))
        if not gated_snapshot_only:
            dense_blk = block_rows[0]
            skip_blk = block_rows[1]
            for row in block_rows:
                row['speedup_vs_dense'] = dense_blk['block_cycles'] / row['block_cycles']
                row['speedup_vs_skip_l64'] = skip_blk['block_cycles'] / row['block_cycles']
                row['core_energy_saving_pct_vs_dense'] = 100.0 * (
                    1.0 - row['core_dynamic_energy_mj'] / dense_blk['core_dynamic_energy_mj'])
                row['on_chip_energy_saving_pct_vs_dense'] = 100.0 * (
                    1.0 - row['total_on_chip_energy_mj'] / dense_blk['total_on_chip_energy_mj'])
        save_csv(out / 'block_power.csv', block_rows)

        comp_rows = []
        for comp_name in COMPONENT_ORDER:
            row = dict(component=comp_name)
            for profile in profiles:
                blk = next(b for b in block_rows if b['profile'] == profile)
                dur_us = blk['block_latency_ms'] * 1000.0
                e_uj = sum(group_comp_uj[(g['operator'], g['k'], profile)][comp_name]
                           for g in group_rows if g['profile'] == profile)
                w_mean = e_uj / dur_us
                total_e_uj = blk['core_dynamic_energy_mj'] * 1000.0
                row[f'{profile}_w'] = w_mean
                row[f'{profile}_pct'] = 100.0 * e_uj / total_e_uj
                row[f'{profile}_mj'] = e_uj / 1000.0
            if not gated_snapshot_only:
                row['energy_saved_skip_vs_dense_mj'] = row['dense_l64_mj'] - row['skip_l64_mj']
                row['energy_saved_full_vs_dense_mj'] = row['dense_l64_mj'] - row['skip_l64_snapshot_reuse_mj']
            comp_rows.append(row)
        save_csv(out / 'component_power.csv', comp_rows)

        atomic_json(out / 'energy_summary.json', dict(
            input_kind=manifest['input_kind'],
            kv_bits=kv_bits,
            kv_quant_scheme=manifest['kv_quant_scheme'],
            manifest_sha256=manifest_sha,
            source_manifest_sha256=manifest['source_manifest_sha256'],
            serial_dcp=str(serial_dcp) if serial_dcp else None,
            row_zero_gate=gated_snapshot_only,
            full_saif=full_saif,
            snapshot_dcp=str(snapshot_dcp),
            total_gate_jobs=len(gate_tasks),
            total_gate_cycles_simulated=total_gate_cycles,
            calibrations=calibrations,
            block=block_rows,
            components=comp_rows,
        ))
        return block_rows
    finally:
        shutil.rmtree(shm_root, ignore_errors=True)


def run_captured_suite(samples_path: Path, out: Path, serial_dcp: Path, snapshot_dcp: Path,
                       rate: int, vcs_jobs: int, vivado_jobs: int):
    out.mkdir(parents=True, exist_ok=True)
    shm_base = Path('/dev/shm') if Path('/dev/shm').is_dir() else Path('/tmp')
    extract_scratch = Path(tempfile.mkdtemp(prefix='chipds_extract_', dir=shm_base))
    try:
        raw_expert = extract_expert_dir(samples_path, extract_scratch)
        shared_compile = out / 'shared_compile'
        shared_compile.mkdir(exist_ok=True)
        comparison = []
        gate_cache = {}

        # Serial execution: Round 1 = captured INT8 KV, Round 2 = captured INT4 KV (Scheme A).
        for kv_bits in (8, 4):
            tag = f'kv_int{kv_bits}'
            print(f'=== Starting {tag} (VCS RTL measurement + post-route SAIF power) ===', flush=True)
            sub = out / tag
            sub.mkdir(exist_ok=True)
            inputs_dir = sub / 'inputs'
            if not (inputs_dir / 'manifest.json').is_file():
                normalize_captured_dataset(raw_expert, inputs_dir, kv_bits=kv_bits)
            if not (sub / 'vcs_rtl/block.csv').is_file():
                run_vcs_rtl_suite(inputs_dir, sub / 'vcs_rtl', rate, sim='vcs')
            else:
                print(f'[RESUME] Reusing completed VCS RTL results in {sub / "vcs_rtl"}', flush=True)
            blk_power = run_power_on_prepared_inputs(
                inputs_dir, sub / 'power', serial_dcp, snapshot_dcp,
                rate, vcs_jobs, vivado_jobs, shared_compile, gate_cache=gate_cache)
            comparison.extend(blk_power)

        # Cross-precision comparison for each hardware profile.
        by_key = {(r['kv_bits'], r['profile']): r for r in comparison}
        comp_table = []
        for profile in PROFILES:
            r8, r4 = by_key[(8, profile)], by_key[(4, profile)]
            comp_table.append(dict(
                profile=profile,
                int8_cycles=r8['block_cycles'],
                int4_cycles=r4['block_cycles'],
                kv_int4_speedup_vs_int8=r8['block_cycles'] / r4['block_cycles'],
                int8_latency_ms=r8['block_latency_ms'],
                int4_latency_ms=r4['block_latency_ms'],
                int8_gops=r8['gops'],
                int4_gops=r4['gops'],
                int8_weight_bytes=r8['weight_bytes'],
                int4_weight_bytes=r4['weight_bytes'],
                weight_bytes_saving_pct=100.0 * (1.0 - r4['weight_bytes'] / r8['weight_bytes']),
                int8_core_dynamic_w=r8['mean_core_dynamic_w'],
                int4_core_dynamic_w=r4['mean_core_dynamic_w'],
                int8_core_energy_mj=r8['core_dynamic_energy_mj'],
                int4_core_energy_mj=r4['core_dynamic_energy_mj'],
                core_energy_saving_pct_int4_vs_int8=100.0 * (
                    1.0 - r4['core_dynamic_energy_mj'] / r8['core_dynamic_energy_mj']),
                int8_core_gops_per_w=r8['core_gops_per_w'],
                int4_core_gops_per_w=r4['core_gops_per_w'],
                int8_on_chip_energy_mj=r8['total_on_chip_energy_mj'],
                int4_on_chip_energy_mj=r4['total_on_chip_energy_mj'],
            ))
        save_csv(out / 'kv_int8_vs_int4_comparison.csv', comp_table)
        atomic_json(out / 'suite_summary.json', dict(
            samples_path=str(samples_path.resolve()),
            samples_sha256=digest(samples_path) if samples_path.is_file() else None,
            block_power_rows=comparison,
            kv_int8_vs_int4=comp_table,
        ))
        print('=== ALL CAPTURED PI05 RUNS (INT8 KV & INT4 KV) COMPLETED SUCCESSFULLY ===', flush=True)
    finally:
        shutil.rmtree(extract_scratch, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--samples', type=Path, required=True,
                        help='pi05_phaseq_gemm_samples.zip or extracted expert directory')
    parser.add_argument('--out', type=Path, required=True, help='suite output directory')
    parser.add_argument('--serial-dcp', type=Path, default=DEFAULT_SERIAL_DCP)
    parser.add_argument('--snapshot-dcp', type=Path, default=DEFAULT_SNAPSHOT_DCP)
    parser.add_argument('--gbps', type=int, default=16)
    parser.add_argument('--vcs-jobs', type=int, default=10)
    parser.add_argument('--vivado-jobs', type=int, default=5)
    args = parser.parse_args()
    run_captured_suite(args.samples, args.out.resolve(), args.serial_dcp,
                       args.snapshot_dcp, args.gbps, args.vcs_jobs, args.vivado_jobs)


if __name__ == '__main__':
    main()
