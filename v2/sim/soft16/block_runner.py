"""Reusable multi-operator GEMM block RTL replay and CSV aggregation helpers."""
import csv
import json
import re
from pathlib import Path
from statistics import mean

from replay_lib import CLOCK_PERIOD_NS, ROOT, command, compile_replay, digest, plusargs, save_csv, write_json
from vectors import C, LANES, LINEAR_GROUPS, LINEARS, OPERATORS, P, fused_entry, instances, output_slices, prepare, read_manifest

PROFILES = ('dense_l64', 'skip_l64', 'skip_l64_snapshot_reuse')
DEFAULT_STEPS = 10


def replay(directory: Path, group: dict, profile: str, rate: int, executable, p: int = P, c: int = C) -> dict:
    optimized = profile == PROFILES[2]
    skip = profile != PROFILES[0]
    k, tiles = group['k'], group['tiles']
    reuse = group['reuse_tiles'] if optimized else 1
    expect = group['skip_issues' if skip else 'dense_issues']
    dest = directory / profile
    dest.mkdir()
    for name in ('act.mem', 'weight.mem', 'plane.mem'):
        stream = 'resident_w.mem' if name == 'weight.mem' and optimized else name
        (dest / name).symlink_to(directory / stream)

    log_path = dest / 'rtl.log'
    command([*executable, *plusargs(tiles, int(skip), expect, rate), f'+k={k}', f'+reuse_tiles={reuse}'], dest, log_path)
    log = log_path.read_text()
    transfers = re.search(r'^INPUT_WRITES ia=(\d+) weight=(\d+)$', log, re.M)
    overlap = re.search(r'^OVERLAP compute_drain=(\d+) ', log, re.M)
    if 'BW_PASS' not in log.splitlines() or not transfers or not overlap:
        raise ValueError(f'{log_path}: missing scoreboard pass or counters')
    ia, weight = map(int, transfers.groups())
    concurrent = int(overlap[1])
    start, end, issues, comp, drain, load, ctrl, lc, ld, writes = map(int, (dest / 'metrics.txt').read_text().split())
    cycles = end - start
    ia_bytes = ia * p * (16 if optimized else 1)
    weight_bytes = weight * (c // 2)
    expected_ia = tiles * ((k + 15) // 16 if optimized else k)
    if (issues != expect or ia != expected_ia or weight != writes or weight != k * (tiles // reuse)
            or cycles <= 0 or cycles != comp + drain - concurrent + load + ctrl
            or (not optimized and concurrent != 0) or cycles * CLOCK_PERIOD_NS * rate < ia_bytes + weight_bytes):
        raise ValueError(f'{dest}: unexpected issues, transfers or cycle accounting')
    return dict(k=k, tiles=tiles, reuse_tiles=reuse, issues=issues, drains=4 * tiles, cycles=cycles,
                dense_issues=group['dense_issues'], skip_issues=group['skip_issues'],
                output_beats=4 * tiles * p * (c // LANES),
                mapped_slots=group['skip_mapped_slots' if skip else 'dense_mapped_slots'],
                compute_cycles=comp, drain_cycles=drain, compute_drain_overlap=concurrent,
                load_only_cycles=load, control_cycles=ctrl, load_compute_overlap=lc, load_drain_overlap=ld,
                ia_writes=ia, weight_writes=weight, ia_bytes=ia_bytes, weight_bytes=weight_bytes)


def rates(macs: int, cycles: int) -> dict:
    ns = cycles * CLOCK_PERIOD_NS
    return dict(latency_ms=ns / 1e6, gmac_s=macs / ns, gops=2 * macs / ns)


def utilization(issues: int, mapped_slots: int, cycles: int, p: int = P, c: int = C) -> dict:
    return dict(issue_rate_pct=100 * issues / cycles, mapped_pe_util_pct=100 * mapped_slots / (cycles * p * c))


def report_operator(entry: dict, raw_rows: list[dict], layout: str = 'serial',
                    p: int = P, c: int = C, profiles=PROFILES) -> list[dict]:
    multiplicity = instances(entry)
    m, k, n = (entry[key] for key in ('m', 'k', 'n'))
    macs = m * k * n * multiplicity
    episode_rates = entry.get('episode_lhs_skip')
    rows = []
    for profile in profiles:
        parts = [r for r in raw_rows if r['profile'] == profile]
        sample_cycles = sum(r['cycles'] for r in parts)
        issues = sum(r['issues'] for r in parts)
        mapped_slots = sum(r['mapped_slots'] for r in parts)
        cycles = sample_cycles * multiplicity
        capture_skip = 100 * mean(entry['sample_lhs_skip'])
        skip_pct = 100 * (1 - sum(r['skip_issues'] for r in parts) / sum(r['dense_issues'] for r in parts))
        rows.append(dict(array_rows=p, array_cols=c, operator=entry['operator'], profile=profile,
                         m=m, k=k, n=n, rhs_bits=entry['rhs_bits'],
                         rhs_layout=layout, w4_passes=1 if layout == 'paired' else entry['rhs_bits'] // 4,
                         matrix_instances=multiplicity, sample_rtl_cycles=sample_cycles,
                         sample_issues=issues, sample_drains=sum(r['drains'] for r in parts),
                         sample_mapped_slots=mapped_slots, **utilization(issues, mapped_slots, sample_cycles, p, c),
                         op_cycles=cycles, logical_macs=macs, **rates(macs, cycles),
                         sample_bg_skip_pct=skip_pct, capture_p8_sample_bg_skip_pct=capture_skip,
                         layer_episode_bg_skip_pct=100 * mean(episode_rates) if episode_rates and p == 8 else None,
                         capture_p8_episode_bg_skip_pct=100 * mean(episode_rates) if episode_rates else None))
    dense = next((row['op_cycles'] for row in rows if row['profile'] == PROFILES[0]), None)
    for row in rows:
        row['speedup_vs_dense'] = dense / row['op_cycles'] if dense is not None else None
    return rows


def report_pv_comparison(out: Path, entries: list[dict], c: int = C, profiles=PROFILES) -> None:
    by_case = {(r['profile'], r['rhs_layout']): r for r in entries}
    rows = []
    for profile in profiles:
        serial, paired = (by_case[profile, layout] for layout in ('serial', 'paired'))
        n = serial['n']
        serial_tiles = 2 * ((n + c - 1) // c)
        paired_tiles = (n + c // 2 - 1) // (c // 2)
        for field in ('sample_issues', 'sample_drains'):
            if serial[field] * paired_tiles != paired[field] * serial_tiles:
                raise ValueError(f'{profile}: serial/paired {field} disagree with the column tiling')
        row = dict(profile=profile, logical_macs=serial['logical_macs'],
                   serial_to_paired_speedup=serial['op_cycles'] / paired['op_cycles'])
        for result in (serial, paired):
            layout = result['rhs_layout']
            for field in ('sample_issues', 'sample_drains', 'sample_rtl_cycles', 'op_cycles',
                          'latency_ms', 'gmac_s', 'speedup_vs_dense'):
                row[f'{layout}_{field}'] = result[field]
        rows.append(row)
        print(f"{profile}: {serial['sample_rtl_cycles']} -> {paired['sample_rtl_cycles']} head-0 cycles, "
              f"{row['serial_to_paired_speedup']:.4f}x", flush=True)
    save_csv(out / 'pv_comparison.csv', rows)


def report_block(out: Path, entries: list[dict], block: int, rate: int, fused: bool = False,
                 p: int = P, c: int = C, profiles=PROFILES, *,
                 expected_jobs=None, attention_heads=None,
                 attention_method: str = 'head0_rtl_times_manifest_heads',
                 layers: int = 16, steps: int = DEFAULT_STEPS) -> None:
    results = []
    expected = expected_jobs if expected_jobs is not None else ({*LINEAR_GROUPS, 'qk', 'pv'} if fused else set(OPERATORS))
    for profile in profiles:
        ops = [r for r in entries if r['profile'] == profile]
        if len(ops) != len(expected) or {r['operator'] for r in ops} != expected:
            raise ValueError('Incomplete expert block')
        cycles = sum(r['op_cycles'] for r in ops)
        macs = sum(r['logical_macs'] for r in ops)
        measured = rates(macs, cycles)
        pv = next(r for r in ops if r['operator'].split('.')[0] == 'pv')
        issues = sum(r['sample_issues'] * r['matrix_instances'] for r in ops)
        slots = sum(r['sample_mapped_slots'] * r['matrix_instances'] for r in ops)
        row = dict(profile=profile, array_rows=p, array_cols=c, linear_layout='fused' if fused else 'separate',
                   pv_layout=pv['rhs_layout'], attention_method=attention_method,
                   attention_heads=attention_heads or pv['matrix_instances'], sampled_block=block,
                   input_gbps=rate, clock_mhz=1000 / CLOCK_PERIOD_NS,
                   issues=issues, **utilization(issues, slots, cycles, p, c),
                   block_cycles=cycles, block_macs=macs, block_latency_ms=measured['latency_ms'],
                   gmac_s=measured['gmac_s'], gops=measured['gops'],
                   layers=layers, denoise_steps=steps,
                   estimated_diffusion_gemm_cycles=cycles * layers * steps,
                   estimated_diffusion_gemm_ms=measured['latency_ms'] * layers * steps)
        results.append(row)
    by_profile = {r['profile']: r['block_cycles'] for r in results}
    for row in results:
        cycles = row['block_cycles']
        for name, key in [('dense_l64', 'speedup_vs_dense'), ('skip_l64', 'speedup_vs_skip_l64')]:
            row[key] = by_profile[name] / cycles if name in by_profile else None
        print(f"{row['profile']}: {cycles:,} cycles/block, {row['block_latency_ms']:.6f} ms, "
              f"{row['gops']:.3f} GOPS, "
              f"{row['estimated_diffusion_gemm_ms']:.4f} ms / {layers} x {steps}", flush=True)
    save_csv(out / 'block.csv', results)


def report_linear(out: Path, rows: list[dict], block: int, rate: int, layout: str, records: dict,
                  p: int = P, c: int = C, profiles=PROFILES) -> None:
    expected = set(LINEAR_GROUPS if layout == 'fused' else LINEARS)
    captured_macs = sum(records[op]['m'] * records[op]['k'] * records[op]['n'] for op in LINEARS)
    results = []
    for profile in profiles:
        jobs = [r for r in rows if r['profile'] == profile]
        if len(jobs) != len(expected) or {r['operator'] for r in jobs} != expected:
            raise ValueError('Incomplete linear projection suite')
        cycles = sum(r['op_cycles'] for r in jobs)
        macs = sum(r['logical_macs'] for r in jobs)
        if macs != captured_macs:
            raise ValueError(f'{profile}: job MACs {macs} differ from seven captured projections {captured_macs}')
        issues = sum(r['sample_issues'] for r in jobs)
        slots = sum(r['sample_mapped_slots'] for r in jobs)
        result = dict(profile=profile, array_rows=p, array_cols=c, linear_layout=layout, sampled_block=block,
                      input_gbps=rate, clock_mhz=1000 / CLOCK_PERIOD_NS, projections=len(LINEARS), jobs=len(jobs),
                      cycles=cycles, logical_macs=macs, issues=issues, drains=sum(r['sample_drains'] for r in jobs),
                      **rates(macs, cycles), **utilization(issues, slots, cycles, p, c))
        results.append(result)
        print(f"{profile}: {cycles:,} cycles for seven projections, {result['gops']:.3f} GOPS", flush=True)
    dense = next((row['cycles'] for row in results if row['profile'] == PROFILES[0]), None)
    for row in results:
        row['speedup_vs_dense'] = dense / row['cycles'] if dense is not None else None
    save_csv(out / 'linear.csv', results)


def compare_arrays(out: Path, shapes=('8x256', '10x128')) -> None:
    """Compare completed block reports using the same capture, mapping and bandwidth."""
    workloads = []
    reports = []
    for shape in shapes:
        directory = out / shape
        workload = json.loads((directory / 'workload.json').read_text())
        if (workload['array_rows'], workload['array_cols']) != tuple(map(int, shape.split('x'))):
            raise ValueError(f'{directory}: unexpected RTL array geometry')
        workloads.append(workload)
        with (directory / 'block.csv').open() as f:
            rows = list(csv.DictReader(f))
        by_profile = {row['profile']: row for row in rows}
        if len(by_profile) != len(rows) or set(by_profile) != set(workload['profiles']):
            raise ValueError(f'{directory}: incomplete or duplicated block profiles')
        reports.append(by_profile)

    for key in ('manifest_sha256', 'captured_block', 'input_kind', 'input_gbps', 'clock_ns', 'sim',
                'drain_lanes', 'linear_layout', 'pv_layout', 'attention_method', 'profiles'):
        if workloads[0][key] != workloads[1][key]:
            raise ValueError(f'array reports disagree on {key}')

    rows = []
    s0, s1 = shapes
    for profile in workloads[0]['profiles']:
        old, new = (report[profile] for report in reports)
        macs = int(old['block_macs'])
        if macs != int(new['block_macs']):
            raise ValueError(f'{profile}: logical block MAC counts differ')
        old_cycles, new_cycles = int(old['block_cycles']), int(new['block_cycles'])
        rows.append({
            'profile': profile,
            'block_macs': macs,
            f'cycles_{s0}': old_cycles,
            f'cycles_{s1}': new_cycles,
            f'latency_ms_{s0}': old['block_latency_ms'],
            f'latency_ms_{s1}': new['block_latency_ms'],
            f'gops_{s0}': old['gops'],
            f'gops_{s1}': new['gops'],
            f'speedup_{s1}_vs_{s0}': old_cycles / new_cycles,
        })
    save_csv(out / 'comparison.csv', rows)


def run_operator(out: Path, source: Path, directory: Path, entry: dict, sources: list[dict],
                 op: str, layout: str, profiles, rate: int, sim: str, p: int, c: int,
                 runs: dict, prepare_only: bool):
    array = f'{p}x{c}'
    groups = prepare(source, directory, entry, paired=(layout == 'paired'), members=sources, p=p, c=c)
    write_json(directory / 'groups.json', groups)
    if prepare_only:
        return [], []
    parts = []
    for group in groups:
        k = group['k']
        for profile in profiles:
            wide_snapshot = profile == PROFILES[2]
            key = wide_snapshot
            if key not in runs:
                build = out / 'compile' / f"{array}-{'snapshot' if wide_snapshot else 'row'}"
                build.mkdir(parents=True)
                runs[key] = compile_replay(build, k, LANES, sim, ia_window=wide_snapshot, snapshot=wide_snapshot, p=p, c=c)
            print(f"  {profile} K={k}, {group['tiles']} tiles", flush=True)
            metrics = replay(directory / f'k{k}', group, profile, rate, runs[key], p, c)
            parts.append(dict(operator=op, profile=profile, rhs_layout=layout, **metrics))
    return parts, report_operator(entry, parts, layout, p, c, profiles)


def run_captured_cli(default_samples: Path | None = None, argv=None) -> None:
    """Generic CLI to replay any Phase-Q-format captured GEMM manifest directory."""
    import argparse

    parser = argparse.ArgumentParser(description='Replay captured Expert GEMMs on the soft16 L64 RTL core.')
    parser.add_argument('--samples', type=Path, default=default_samples,
                        required=(default_samples is None), help='expert directory containing manifest.json')
    parser.add_argument('--out', type=Path, required=True, help='new output directory')
    parser.add_argument('--sim', choices=('vcs', 'iverilog', 'verilator'), default='vcs')
    parser.add_argument('--gbps', type=int, default=16, help='shared IA + RHS input GB/s (decimal)')
    parser.add_argument('--array', choices=('8x256', '10x128', '10x256'),
                        help='physical P x C (default: 10x256 for --block, 8x256 otherwise)')
    parser.add_argument('--block', action='store_true',
                        help='complete Expert block GEMMs: shared-IA projections, QK and PV (paired by default)')
    parser.add_argument('--profile', choices=PROFILES, action='append',
                        help='select one or more hardware profiles (default: all three)')
    parser.add_argument('--operator', choices=tuple(dict.fromkeys((*OPERATORS, *LINEAR_GROUPS))),
                        help='run a single operator, omitting block extrapolation')
    parser.add_argument('--linear-layout', choices=('fused', 'separate'),
                        help='seven linear projections only; the default suite fuses Q/K/V and Gate/Up')
    parser.add_argument('--pv-layout', choices=('serial', 'paired', 'compare'),
                        help='PV low/high W4 mapping; compare replays PV alone using both layouts')
    parser.add_argument('--prepare-only', action='store_true', help='check captures and emit replay vectors only')
    args = parser.parse_args(argv)
    if args.gbps <= 0:
        parser.error('--gbps must be positive')
    if args.block and (args.operator or args.linear_layout or args.pv_layout == 'compare'):
        parser.error('--block supports --pv-layout paired or serial; --operator and --linear-layout select other suites')
    if args.linear_layout and (args.pv_layout or args.operator):
        parser.error('--linear-layout selects the seven-projection suite; use it without --pv-layout or --operator')
    if args.pv_layout in ('paired', 'compare') and args.operator not in (None, 'pv'):
        parser.error('--pv-layout paired/compare applies to PV')
    linear = args.linear_layout
    if not args.block and not args.operator and not args.pv_layout and not linear:
        linear = 'fused'
    array = args.array or ('10x256' if args.block else '8x256')
    p, c = map(int, array.split('x'))
    profiles = tuple(profile for profile in PROFILES if not args.profile or profile in args.profile)
    source = args.samples.resolve()
    out = args.out.resolve()
    compare = args.pv_layout == 'compare'
    if args.block:
        job_members = dict(LINEAR_GROUPS, qk=('qk',), pv=('pv',))
    elif linear:
        job_members = LINEAR_GROUPS if linear == 'fused' else {op: (op,) for op in LINEARS}
    elif compare:
        job_members = {'pv': ('pv',)}
    else:
        job_members = {op: LINEAR_GROUPS.get(op, (op,)) for op in ((args.operator,) if args.operator else OPERATORS)}
    pv_layout = args.pv_layout or ('paired' if args.block else 'serial')
    layouts = {'pv': pv_layout, 'qk': 'serial'}
    cases = [('pv', 'serial'), ('pv', 'paired')] if compare else [(op, layouts.get(op, 'w4')) for op in job_members]
    selected = tuple(op for group in job_members.values() for op in group)
    manifest, records = read_manifest(source, selected)
    members = {job: [records[op] for op in names] for job, names in job_members.items()}
    out.mkdir(parents=True, exist_ok=False)
    write_json(out / 'workload.json', dict(
        sample_dir=str(source), manifest_sha256=digest(source / 'manifest.json'),
        captured_block=manifest['block'], input_kind=manifest.get('input_kind', 'capture'),
        sim=args.sim, input_gbps=args.gbps, clock_ns=CLOCK_PERIOD_NS,
        array_rows=p, array_cols=c, drain_lanes=LANES, profiles=profiles,
        linear_layout='fused' if args.block else linear, pv_layout=pv_layout if 'pv' in selected else None,
        attention_method='head0_rtl_times_manifest_heads' if {'qk', 'pv'}.intersection(selected) else None,
        prepare_only=args.prepare_only, operators=[records[op] for op in selected],
        output_slices={job: list(output_slices(entries)) for job, entries in members.items()},
    ))
    runs, all_parts, all_operators = {}, [], []
    for op, layout in cases:
        sources = members[op]
        entry = fused_entry(op, sources, p=p) if len(sources) > 1 else sources[0]
        instances(entry)
        print(f"{op} ({layout}): M,K,N={entry['m']},{entry['k']},{entry['n']} — preparing", flush=True)
        directory = out / op / layout if compare else out / op
        parts, rows = run_operator(out, source, directory, entry, sources, op, layout, profiles,
                                   args.gbps, args.sim, p, c, runs, args.prepare_only)
        if args.prepare_only:
            continue
        all_parts.extend(parts)
        all_operators.extend(rows)
        save_csv(out / 'groups.csv', all_parts)
        save_csv(out / 'operators.csv', all_operators)
    if args.prepare_only:
        return
    if linear:
        report_linear(out, all_operators, manifest['block'], args.gbps, linear, records, p, c, profiles)
    elif compare:
        report_pv_comparison(out, all_operators, c, profiles)
    elif not args.operator:
        report_block(out, all_operators, manifest['block'], args.gbps, args.block, p, c, profiles)


if __name__ == '__main__':
    run_captured_cli()
