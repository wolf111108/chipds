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

import numpy as np

from component_power import INSTANCES
from fixture import wire_registered_netlist, write_adapter
from measure import CLOCK_PERIOD_NS, command, digest, plusargs, save_csv
from phaseq_expert import PROFILES, write_json
from phaseq_vectors import LANES, fused_entry, output_slices, prepare
from pi05_block import COLS, DEFAULT_PREFIX, HEADS, LAYERS, ROWS, generate
from run import ROOT, matrix

HERE = Path(__file__).resolve().parent
DEFAULT_SERIAL_DCP = ROOT / 'build/registered-serial-10x256-af5acbf/v2_resident_registered_routed.dcp'
DEFAULT_SNAPSHOT_DCP = ROOT / 'build/registered-snapshot-10x256-af5acbf/v2_resident_registered_routed.dcp'
ARCHIVED_WORKLOAD = ROOT / 'v2/docs/evidence/pi05_bg50_mqa_10x256_af5acbf/workload.json'
STEPS = 10
FULL_CYCLE_LIMIT = 65000
CALIBRATION_CASES = {('qkv_proj', 256)}
COMPONENT_ORDER = (
    'PE array',
    'IA buffer',
    'Weight buffer',
    'Sparse frontend and operand control',
    'Dequantizers',
    'Output drain and FIFO',
    'Control, clocks and other residual',
    'Core dynamic total',
)


def atomic_json(path: Path, data):
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(data, indent=2) + '\n')
    tmp.replace(path)


def parse_components(report_text: str, total_w: float):
    """Extract disjoint functional component watts from Vivado report_power -hier."""
    found = {key: [] for key in INSTANCES}
    for line in report_text.splitlines():
        fields = [field.strip() for field in line.strip().strip('|').split('|')]
        if len(fields) != 2:
            continue
        label = fields[0].split(' (')[0].strip()
        for key, (instance, _) in INSTANCES.items():
            if re.search(r'(?:^|[./\s])' + instance + '$', label):
                val = fields[1]
                if re.fullmatch(r'\d+(?:\.\d+)?', val):
                    found[key].append(float(val))
                elif val == '<0.001':
                    found[key].append(0.0)
                else:
                    found[key].append(None)
    value = {}
    leaf_arrays = {'ia', 'weight', 'dequant'}
    for key, values in found.items():
        expected = INSTANCES[key][1]
        if None in values or len(values) > expected or (key not in leaf_arrays and len(values) != expected):
            raise ValueError(f'hierarchy {key}: matched {len(values)}/{expected} rows in power.rpt')
        value[key] = sum(values)

    def residual(parent_w, parent_rows, children):
        raw = parent_w - sum(value[c] for c in children)
        # Vivado prints each hierarchy row rounded to 0.001 W (1 mW).
        # Summing N rounded rows has worst-case rounding drift <= 0.001 * (N + parent_rows).
        child_rows = sum(INSTANCES[c][1] for c in children)
        tol = 0.001 * (child_rows + parent_rows) + 1e-9
        if raw < -tol:
            raise ValueError(f'negative hierarchy residual {raw:.6f} W (< -{tol:.6f} W) for {children}')
        return max(0.0, raw)

    raw_groups = {
        'PE array': value['pe'],
        'IA buffer': value['ia'],
        'Weight buffer': value['weight'],
        'Sparse frontend and operand control': residual(value['front'], 1, ('ia', 'weight')),
        'Dequantizers': value['dequant'],
        'Output drain and FIFO': residual(value['drain'], 1, ('dequant',)),
        'Control, clocks and other residual': residual(total_w, 1, ('pe', 'front', 'drain')),
    }
    # Normalize minor 1-mW table-rounding drift onto non-zero components so parts sum to total_w.
    raw_sum = sum(raw_groups.values())
    scale = (total_w / raw_sum) if raw_sum > 0 else 1.0
    groups = {k: v * scale for k, v in raw_groups.items()}
    groups['Core dynamic total'] = total_w
    return groups


def reconstruct_differential(full_cycles, short_obs, long_obs):
    """Exact Head+Interior+Tail energy from N_short (head+tail) and N_long (head+interior+tail)."""
    c_short, c_long = short_obs['cycles'], long_obs['cycles']
    if not (0 < c_short < c_long <= full_cycles):
        raise ValueError(f'invalid cycle ordering: short={c_short}, long={c_long}, full={full_cycles}')
    t_short_us = c_short * CLOCK_PERIOD_NS / 1000.0
    t_long_us = c_long * CLOCK_PERIOD_NS / 1000.0
    t_full_us = full_cycles * CLOCK_PERIOD_NS / 1000.0
    dt_us = t_long_us - t_short_us

    def interp_energy_uj(w_short, w_long):
        e_short = w_short * t_short_us
        e_long = w_long * t_long_us
        p_interior = (e_long - e_short) / dt_us
        if p_interior <= 0:
            raise ValueError(f'non-positive steady-state interior power {p_interior}')
        e_full = e_short + p_interior * (t_full_us - t_short_us)
        return e_full, e_full / t_full_us, p_interior

    e_core_uj, w_core, w_interior = interp_energy_uj(
        short_obs['u_dut_dynamic_w'], long_obs['u_dut_dynamic_w'])
    e_dev_dyn_uj, w_dev_dyn, _ = interp_energy_uj(
        short_obs['device_dynamic_w'], long_obs['device_dynamic_w'])
    w_static = (short_obs['device_static_w'] * t_short_us +
                ((long_obs['device_static_w'] * t_long_us - short_obs['device_static_w'] * t_short_us) / dt_us) *
                (t_full_us - t_short_us)) / t_full_us

    comp_w = {}
    comp_uj = {}
    for name in COMPONENT_ORDER:
        if name == 'Core dynamic total':
            comp_w[name] = w_core
            comp_uj[name] = e_core_uj
            continue
        e_s = short_obs['components_w'][name] * t_short_us
        e_l = long_obs['components_w'][name] * t_long_us
        p_int = max(0.0, (e_l - e_s) / dt_us)
        e_f = e_s + p_int * (t_full_us - t_short_us)
        comp_uj[name] = e_f
        comp_w[name] = e_f / t_full_us

    part_sum = sum(comp_uj[k] for k in COMPONENT_ORDER if k != 'Core dynamic total')
    if part_sum > 0:
        factor = e_core_uj / part_sum
        for k in COMPONENT_ORDER:
            if k != 'Core dynamic total':
                comp_uj[k] *= factor
                comp_w[k] = comp_uj[k] / t_full_us

    return dict(
        u_dut_dynamic_w=w_core,
        steady_interior_dynamic_w=w_interior,
        core_dynamic_energy_uj=e_core_uj,
        device_dynamic_w=w_dev_dyn,
        device_static_w=w_static,
        total_on_chip_w=w_dev_dyn + w_static,
        total_on_chip_energy_uj=(w_dev_dyn + w_static) * t_full_us,
        match_pct=min(short_obs['match_pct'], long_obs['match_pct']),
        matched_nets=min(short_obs['matched_nets'], long_obs['matched_nets']),
        total_nets=long_obs['total_nets'],
        confidence=long_obs['confidence'],
        components_w=comp_w,
        components_uj=comp_uj,
    )


def slice_pair_tiles(tiles: int, reuse: int):
    """Choose (N_short, N_long) preserving both w_group<2 startup and w_group==w_groups tail."""
    if reuse == 1:
        if tiles < 12 or tiles % 2 != 0:
            return None
        return 4, 12
    w_groups = tiles // reuse
    if w_groups < 4:
        return None
    return 2 * reuse, 4 * reuse


def prefix_issues(act_mem: Path, k: int, sub_tiles: int, skip: int, p: int = ROWS):
    if not skip:
        return 4 * k * sub_tiles
    total = 0
    with act_mem.open() as af:
        for _ in range(sub_tiles):
            a = matrix(af, k, p, 8)
            magnitude = np.where(a < 0, ~a, a)
            for g in range(4):
                digits = ((magnitude >> (2 * g)) & 3) + ((a < 0) & (g == 0))
                total += int(np.any(digits != 0, axis=1).sum())
    return total


def compile_rtl_pair(out: Path, rate_lanes=LANES):
    rtl_dir = out / 'compile_rtl'
    rtl_dir.mkdir(parents=True, exist_ok=True)
    files = [ROOT / line.strip() for line in (ROOT / 'v2/rtl/files.f').read_text().splitlines()
             if line.strip() and not line.startswith('#')]
    exes = {}
    for snapshot in (False, True):
        tag = 'snapshot' if snapshot else 'serial'
        work = rtl_dir / tag
        work.mkdir(exist_ok=True)
        exe = work / 'simv'
        if not exe.is_file():
            defines = ['BG_PE_BEHAVIORAL', 'V2_SOFT16_PLANE', 'BW_K=768', f'SOFT_LANES={rate_lanes}',
                       f'BW_P={ROWS}', f'BW_C={COLS}', 'BW_IA_WINDOW']
            if snapshot:
                defines.append('V2_ACC_SNAPSHOT')
            cmd = ['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-j4', '-top', 'tb_bw',
                   *['+define+' + d for d in defines], '-o', exe, *files, HERE / 'tb_stream.sv']
            command(cmd, work, work / 'compile.log')
        exes[snapshot] = exe
    return exes


def run_rtl_trace(exe: Path, vec_dir: Path, work: Path, tiles: int, skip: int, expect_issues,
                  rate: int, k: int, reuse: int, *, pv_windows=False):
    work.mkdir(parents=True, exist_ok=True)
    for name in ('act.mem', 'weight.mem', 'plane.mem'):
        stream = 'resident_w.mem' if name == 'weight.mem' and reuse > 1 else name
        link = work / name
        if not link.exists():
            link.symlink_to((vec_dir / stream).resolve())
    args = [exe, '+vcs+lic+wait', *plusargs(tiles, skip, expect_issues, rate), f'+k={k}', f'+reuse_tiles={reuse}']
    if pv_windows:
        args.append('+pv_windows')
    log_path = work / 'rtl.log'
    command(args, work, log_path)
    log = log_path.read_text()
    if 'BW_PASS' not in log.splitlines():
        raise ValueError(f'RTL scoreboard failed in {log_path}')
    transfers = re.search(r'^INPUT_WRITES ia=(\d+) weight=(\d+)$', log, re.M)
    overlap = re.search(r'^OVERLAP compute_drain=(\d+) ', log, re.M)
    metrics_raw = (work / 'metrics.txt').read_text().strip()
    start, end, issues, comp, drain, load, ctrl, lc, ld, writes = map(int, metrics_raw.split())
    cycles = end - start
    ia, weight = map(int, transfers.groups())
    concurrent = int(overlap[1])
    if cycles != comp + drain - concurrent + load + ctrl or issues != expect_issues:
        raise ValueError(f'RTL accounting mismatch in {work}')
    points = {}
    if pv_windows:
        for line in log.splitlines():
            if line.startswith('PV_POINT '):
                vals = list(map(int, line.split()[1:]))
                points[vals[0]] = dict(tile=vals[0], cycle=vals[1], issues=vals[2], beats=vals[3])
    return dict(
        metrics_raw=metrics_raw,
        start=start,
        end=end,
        cycles=cycles,
        issues=issues,
        compute_cycles=comp,
        drain_cycles=drain,
        compute_drain_overlap=concurrent,
        load_only_cycles=load,
        control_cycles=ctrl,
        load_compute_overlap=lc,
        load_drain_overlap=ld,
        ia_writes=ia,
        weight_writes=weight,
        ia_bytes=ia * ROWS * 16,
        weight_bytes=weight * (COLS // 2),
        points=points,
    )


def compile_gate_pair(out: Path, serial_dcp: Path, snapshot_dcp: Path, vivado_root: Path, shm_root: Path):
    gate_dir = out / 'compile_gate'
    gate_dir.mkdir(parents=True, exist_ok=True)
    vivado = vivado_root / 'bin/vivado'
    glbl = vivado_root / 'data/verilog/src/glbl.v'
    unisims = vivado_root / 'data/verilog/src/unisims'
    unimacro = vivado_root / 'data/verilog/src/unimacro'
    retarget = vivado_root / 'data/verilog/src/retarget'
    exes = {}
    for snapshot, dcp in [(False, serial_dcp), (True, snapshot_dcp)]:
        tag = 'snapshot' if snapshot else 'serial'
        work = gate_dir / tag
        work.mkdir(exist_ok=True)
        exe = work / 'simv_gate'
        if not (work / 'compiled.ok').is_file():
            scratch = shm_root / f'export_{tag}'
            scratch.mkdir(parents=True, exist_ok=True)
            try:
                command([vivado, '-mode', 'batch', '-nojournal', '-nolog',
                         '-source', HERE / 'registered_power.tcl',
                         '-tclargs', 'export_any', dcp, scratch],
                        work, work / 'export.log')
                for rpt in ('route_status.rpt', 'timing.rpt'):
                    shutil.copy2(scratch / rpt, work / rpt)
                write_adapter(scratch / 'core.v', work / 'fixture.svh', ia_window=True, runtime_k=True)
                wire_registered_netlist(scratch / 'core.v', scratch / 'bound.v', ia_window=True)
                defines = ['BW_REGISTERED_FIXTURE', 'BW_NETLIST', 'BW_IA_WINDOW',
                           f'BW_P={ROWS}', f'BW_C={COLS}', 'BW_K=768', f'SOFT_LANES={LANES}']
                if snapshot:
                    defines.append('V2_ACC_SNAPSHOT')
                cmd = ['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-j8',
                       '-top', 'tb_bw', '-top', 'glbl', '-top', 'vcs_saif_mon',
                       f'+incdir+{work}',
                       *['+define+' + d for d in defines],
                       '-y', unisims, '-y', unimacro, '-y', retarget, '+libext+.v',
                       glbl, scratch / 'bound.v', HERE / 'tb_stream.sv', HERE / 'vcs_saif_mon.sv',
                       '-o', exe]
                command(cmd, work, work / 'compile_gate.log')
                (work / 'compiled.ok').touch()
            finally:
                shutil.rmtree(scratch, ignore_errors=True)
        exes[snapshot] = exe
    return exes


def run_single_gate_power(task, gate_exes, dcps, vivado_bin: Path, shm_root: Path, vivado_sem: threading.Semaphore):
    dest: Path = task['dest']
    done_file = dest / 'done.json'
    if done_file.is_file():
        return json.loads(done_file.read_text())
    dest.mkdir(parents=True, exist_ok=True)
    saif_bytes = None
    if not ((dest / 'power.rpt').is_file() and (dest / 'summary.json').is_file()):
        snapshot = task['snapshot']
        exe = gate_exes[snapshot]
        dcp = dcps[snapshot]
        vec_dir: Path = task['vec_dir']
        reuse = task['reuse']
        scratch = Path(tempfile.mkdtemp(prefix=f"saif_{task['id']}_", dir=shm_root))
        saif_path = scratch / 'core.saif'
        sub_env = dict(os.environ, TMPDIR=str(scratch))
        try:
            for name in ('act.mem', 'weight.mem', 'plane.mem'):
                stream = 'resident_w.mem' if name == 'weight.mem' and reuse > 1 else name
                (scratch / name).symlink_to((vec_dir / stream).resolve())
            args = [exe, '+vcs+lic+wait', *plusargs(task['tiles'], task['skip'], task['issues'], task['rate']),
                    f"+k={task['k']}", f"+reuse_tiles={reuse}", f"+saif_out={saif_path}"]
            command(args, scratch, dest / 'gate_sim.log', env=sub_env)
            gate_log = (dest / 'gate_sim.log').read_text()
            if 'BW_PASS' not in gate_log.splitlines() or not saif_path.is_file() or saif_path.stat().st_size == 0:
                raise ValueError(f'Gate simulation or SAIF missing in {dest}')
            gate_metrics = (scratch / 'metrics.txt').read_text().strip()
            if gate_metrics != task['rtl_metrics_raw']:
                raise ValueError(f"Gate/RTL metrics mismatch in {dest}: {gate_metrics} != {task['rtl_metrics_raw']}")
            shutil.copy2(scratch / 'metrics.txt', dest / 'metrics.txt')
            saif_bytes = saif_path.stat().st_size
            with vivado_sem:
                command([vivado_bin, '-mode', 'batch', '-nojournal',
                         '-log', dest / 'vivado_power.log',
                         '-source', HERE / 'registered_power.tcl',
                         '-tclargs', 'report_saif', dcp, saif_path, dest],
                        scratch, dest / 'report_stdout.log', env=sub_env)
        finally:
            shutil.rmtree(scratch, ignore_errors=True)

    summary = json.loads((dest / 'summary.json').read_text())
    report_text = (dest / 'power.rpt').read_text()
    comps_w = parse_components(report_text, summary['u_dut_dynamic_w'])
    t_us = task['cycles'] * CLOCK_PERIOD_NS / 1000.0
    comps_uj = {k: v * t_us for k, v in comps_w.items()}
    result = dict(
        id=task['id'],
        tiles=task['tiles'],
        cycles=task['cycles'],
        duration_us=t_us,
        saif_bytes=saif_bytes,
        **summary,
        core_dynamic_energy_uj=summary['u_dut_dynamic_w'] * t_us,
        total_on_chip_energy_uj=summary['total_on_chip_w'] * t_us,
        components_w=comps_w,
        components_uj=comps_uj,
    )
    atomic_json(done_file, result)
    print(f"[DONE] {task['id']}: {task['cycles']} cyc, u_dut={result['u_dut_dynamic_w']:.3f} W, "
          f"match={result['match_pct']}%, E={result['core_dynamic_energy_uj']:.3f} uJ", flush=True)
    return result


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
