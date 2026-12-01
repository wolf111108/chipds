"""Replay shared-IA Expert projections on three L64 packed GEMM configurations."""
import argparse
import json
import re
from pathlib import Path
from statistics import mean

from measure import CLOCK_PERIOD_NS, command, compile_replay, digest, plusargs, save_csv
from phaseq_vectors import (C, LANES, LINEAR_GROUPS, LINEARS, OPERATORS, P, fused_entry,
                           instances, output_slices, prepare, read_manifest)
from run import ROOT

SAMPLES = ROOT / 'data/2026-12-01_phaseQ_block-bg/candidates/expert'
PROFILES = ('dense_l64', 'skip_l64', 'skip_l64_snapshot_reuse')
LAYERS, STEPS = 16, 10


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2) + '\n')


def replay(directory, group, profile, rate, executable):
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
    command([*executable, *plusargs(tiles, int(skip), expect, rate), f'+reuse_tiles={reuse}'], dest, log_path)
    log = log_path.read_text()
    transfers = re.search(r'^INPUT_WRITES ia=(\d+) weight=(\d+)$', log, re.M)
    overlap = re.search(r'^OVERLAP compute_drain=(\d+) ', log, re.M)
    if 'BW_PASS' not in log.splitlines() or not transfers or not overlap:
        raise ValueError(f'{log_path}: missing scoreboard pass or counters')
    ia, weight = map(int, transfers.groups())
    concurrent = int(overlap[1])
    start, end, issues, comp, drain, load, ctrl, lc, ld, writes = map(int, (dest / 'metrics.txt').read_text().split())
    cycles = end - start
    ia_bytes = ia * (128 if optimized else 8)
    weight_bytes = weight * 128
    expected_ia = tiles * ((k+15)//16 if optimized else k)
    if (issues != expect or ia != expected_ia or weight != writes or weight != k*(tiles//reuse)
            or cycles <= 0 or cycles != comp + drain - concurrent + load + ctrl
            or (not optimized and concurrent != 0) or cycles*CLOCK_PERIOD_NS*rate < ia_bytes + weight_bytes):
        raise ValueError(f'{dest}: unexpected issues, transfers or cycle accounting')
    # BW_PASS includes tb_bw's assertion that exactly four drains completed per tile.
    return dict(k=k, tiles=tiles, reuse_tiles=reuse, issues=issues, drains=4*tiles, cycles=cycles,
                mapped_slots=group['skip_mapped_slots' if skip else 'dense_mapped_slots'],
                compute_cycles=comp, drain_cycles=drain, compute_drain_overlap=concurrent,
                load_only_cycles=load, control_cycles=ctrl, load_compute_overlap=lc, load_drain_overlap=ld,
                ia_writes=ia, weight_writes=weight, ia_bytes=ia_bytes, weight_bytes=weight_bytes)


def rates(macs, cycles):
    ns = cycles * CLOCK_PERIOD_NS
    return dict(latency_ms=ns/1e6, gmac_s=macs/ns, gops=2*macs/ns)


def utilization(issues, mapped_slots, cycles):
    return dict(issue_rate_pct=100*issues/cycles, mapped_pe_util_pct=100*mapped_slots/(cycles*P*C))


def report_operator(entry, raw_rows, layout='serial'):
    multiplicity = instances(entry)
    m, k, n = (entry[key] for key in ('m', 'k', 'n'))
    macs = m*k*n*multiplicity
    episode_rates = entry.get('episode_lhs_skip')
    rows = []
    for profile in PROFILES:
        parts = [r for r in raw_rows if r['profile'] == profile]
        sample_cycles = sum(r['cycles'] for r in parts)
        issues = sum(r['issues'] for r in parts)
        mapped_slots = sum(r['mapped_slots'] for r in parts)
        cycles = sample_cycles * multiplicity
        rows.append(dict(operator=entry['operator'], profile=profile, m=m, k=k, n=n, rhs_bits=entry['rhs_bits'],
                         rhs_layout=layout, w4_passes=1 if layout == 'paired' else entry['rhs_bits']//4,
                         matrix_instances=multiplicity, sample_rtl_cycles=sample_cycles,
                         sample_issues=issues, sample_drains=sum(r['drains'] for r in parts),
                         sample_mapped_slots=mapped_slots, **utilization(issues, mapped_slots, sample_cycles),
                         op_cycles=cycles, logical_macs=macs, **rates(macs, cycles),
                         sample_bg_skip_pct=100*mean(entry['sample_lhs_skip']),
                         layer_episode_bg_skip_pct=100*mean(episode_rates) if episode_rates else None,
                         speedup_vs_dense=(rows[0]['op_cycles']/cycles if rows else 1.0)))
    return rows


def report_pv_comparison(out, entries):
    by_case = {(r['profile'], r['rhs_layout']): r for r in entries}
    rows = []
    for profile in PROFILES:
        serial, paired = (by_case[profile, layout] for layout in ('serial', 'paired'))
        # The same LHS is scanned once per physical RHS tile in either mapping.
        n = serial['n']
        serial_tiles = 2 * ((n + C - 1) // C)
        paired_tiles = (n + C//2 - 1) // (C//2)
        for field in ('sample_issues', 'sample_drains'):
            if serial[field] * paired_tiles != paired[field] * serial_tiles:
                raise ValueError(f'{profile}: serial/paired {field} disagree with the column tiling')
        row = dict(profile=profile, logical_macs=serial['logical_macs'],
                   serial_to_paired_speedup=serial['op_cycles']/paired['op_cycles'])
        for result in (serial, paired):
            layout = result['rhs_layout']
            for field in ('sample_issues', 'sample_drains', 'sample_rtl_cycles', 'op_cycles',
                          'latency_ms', 'gmac_s', 'speedup_vs_dense'):
                row[f'{layout}_{field}'] = result[field]
        rows.append(row)
        print(f"{profile}: {serial['sample_rtl_cycles']} -> {paired['sample_rtl_cycles']} head-0 cycles, "
              f"{row['serial_to_paired_speedup']:.4f}x", flush=True)
    save_csv(out/'pv_comparison.csv', rows)


def report_block(out, entries, block, rate):
    results = []
    for profile in PROFILES:
        ops = [r for r in entries if r['profile'] == profile]
        if len(ops) != len(OPERATORS) or {r['operator'] for r in ops} != set(OPERATORS):
            raise ValueError('Incomplete expert block')
        cycles = sum(r['op_cycles'] for r in ops)
        macs = sum(r['logical_macs'] for r in ops)
        measured = rates(macs, cycles)
        pv = next(r for r in ops if r['operator'] == 'pv')
        row = dict(profile=profile, pv_layout=pv['rhs_layout'], sampled_block=block, input_gbps=rate, clock_mhz=1000/CLOCK_PERIOD_NS,
                   block_cycles=cycles, block_macs=macs, block_latency_ms=measured['latency_ms'],
                   gmac_s=measured['gmac_s'], gops=measured['gops'],
                   layers=LAYERS, denoise_steps=STEPS, estimated_diffusion_gemm_cycles=cycles*LAYERS*STEPS,
                   estimated_diffusion_gemm_ms=measured['latency_ms']*LAYERS*STEPS)
        results.append(row)
    by_profile = {r['profile']: r['block_cycles'] for r in results}
    for row in results:
        cycles = row['block_cycles']
        row['speedup_vs_dense'] = by_profile['dense_l64'] / cycles
        row['speedup_vs_skip_l64'] = by_profile['skip_l64'] / cycles
        print(f"{row['profile']}: {cycles:,} cycles/block, {row['block_latency_ms']:.6f} ms, "
              f"{row['gmac_s']:.3f} GMAC/s, {row['speedup_vs_dense']:.4f}x vs dense, "
              f"{row['estimated_diffusion_gemm_ms']:.4f} ms / 16 x 10", flush=True)
    save_csv(out / 'block.csv', results)


def report_linear(out, rows, block, rate, layout, records):
    expected = set(LINEAR_GROUPS if layout == 'fused' else LINEARS)
    captured_macs = sum(records[op]['m'] * records[op]['k'] * records[op]['n'] for op in LINEARS)
    results = []
    for profile in PROFILES:
        jobs = [r for r in rows if r['profile'] == profile]
        if len(jobs) != len(expected) or {r['operator'] for r in jobs} != expected:
            raise ValueError('Incomplete linear projection suite')
        cycles = sum(r['op_cycles'] for r in jobs)
        macs = sum(r['logical_macs'] for r in jobs)
        if macs != captured_macs:
            raise ValueError(f'{profile}: job MACs {macs} differ from seven captured projections {captured_macs}')
        issues = sum(r['sample_issues'] for r in jobs)
        slots = sum(r['sample_mapped_slots'] for r in jobs)
        result = dict(profile=profile, linear_layout=layout, sampled_block=block, input_gbps=rate,
                      clock_mhz=1000/CLOCK_PERIOD_NS, projections=len(LINEARS), jobs=len(jobs),
                      cycles=cycles, logical_macs=macs, issues=issues, drains=sum(r['sample_drains'] for r in jobs),
                      **rates(macs, cycles), **utilization(issues, slots, cycles))
        result['speedup_vs_dense'] = results[0]['cycles']/cycles if results else 1.0
        results.append(result)
        print(f"{profile}: {cycles:,} cycles for seven projections, {result['gops']:.3f} GOPS", flush=True)
    save_csv(out/'linear.csv', results)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--samples', type=Path, default=SAMPLES, help='expert directory containing manifest.json')
    parser.add_argument('--out', type=Path, help='new output directory')
    parser.add_argument('--sim', choices=('vcs', 'iverilog'), default='vcs')
    parser.add_argument('--gbps', type=int, default=16, help='shared IA + RHS input GB/s (decimal)')
    parser.add_argument('--operator', choices=OPERATORS, help='run a single operator, omitting block extrapolation')
    parser.add_argument('--linear-layout', choices=('fused', 'separate'),
                        help='seven linear projections only; the default suite fuses Q/K/V and Gate/Up')
    parser.add_argument('--pv-layout', choices=('serial', 'paired', 'compare'),
                        help='PV low/high W4 mapping; compare replays PV alone using both layouts')
    parser.add_argument('--prepare-only', action='store_true', help='check captures and emit replay vectors only')
    args = parser.parse_args()
    if args.gbps <= 0:
        parser.error('--gbps must be positive')
    if args.linear_layout and (args.pv_layout or args.operator):
        parser.error('--linear-layout selects the seven-projection suite; use it without --pv-layout or --operator')
    if args.pv_layout in ('paired', 'compare') and args.operator not in (None, 'pv'):
        parser.error('--pv-layout paired/compare applies to PV')
    linear = args.linear_layout
    if not args.operator and not args.pv_layout and not linear:
        linear = 'fused'
    default_dir = f'phaseq-linear-{linear}' if linear else 'phaseq-expert-l64'
    source = args.samples.resolve()
    out = (args.out or ROOT/'build'/default_dir).resolve()
    compare = args.pv_layout == 'compare'
    if linear:
        selected = LINEARS
        job_members = LINEAR_GROUPS if linear == 'fused' else {op: (op,) for op in selected}
        cases = [(op, 'w4') for op in job_members]
    elif compare:
        selected = ('pv',)
        cases = [('pv', 'serial'), ('pv', 'paired')]
    else:
        selected = (args.operator,) if args.operator else OPERATORS
        layouts = {'pv': args.pv_layout or 'serial', 'qk': 'serial'}
        cases = [(op, layouts.get(op, 'w4')) for op in selected]
    if not linear:
        job_members = {op: (op,) for op in selected}
    manifest, records = read_manifest(source, selected)
    members = {job: [records[op] for op in names] for job, names in job_members.items()}
    out.mkdir(parents=True, exist_ok=False)
    write_json(out/'workload.json', dict(sample_dir=str(source), manifest_sha256=digest(source/'manifest.json'),
               captured_block=manifest['block'], sim=args.sim, input_gbps=args.gbps, clock_ns=CLOCK_PERIOD_NS,
               linear_layout=linear, pv_layout=(args.pv_layout or 'serial') if 'pv' in selected else None,
               prepare_only=args.prepare_only, operators=[records[op] for op in selected],
               output_slices={job: list(output_slices(entries)) for job, entries in members.items()}))
    runs, all_parts, all_operators = {}, [], []
    for op, layout in cases:
        sources = members[op]
        entry = fused_entry(op, sources) if len(sources) > 1 else sources[0]
        instances(entry)
        print(f"{op} ({layout}): M,K,N={entry['m']},{entry['k']},{entry['n']} — preparing", flush=True)
        directory = out / op / layout if compare else out / op
        groups = prepare(source, directory, entry, paired=(layout == 'paired'), members=sources)
        write_json(directory/'groups.json', groups)
        if args.prepare_only:
            continue
        parts = []
        for group in groups:
            k = group['k']
            for profile in PROFILES:
                wide_snapshot = profile == PROFILES[2]
                key = (k, wide_snapshot)
                if key not in runs:
                    build = out / 'compile' / f"k{k}-{'snapshot' if wide_snapshot else 'row'}"
                    build.mkdir(parents=True)
                    runs[key] = compile_replay(build, k, LANES, args.sim, ia_window=wide_snapshot, snapshot=wide_snapshot)
                print(f"  {profile} K={k}, {group['tiles']} tiles", flush=True)
                metrics = replay(directory / f'k{k}', group, profile, args.gbps, runs[key])
                parts.append(dict(operator=op, profile=profile, rhs_layout=layout, **metrics))
        all_parts.extend(parts)
        all_operators.extend(report_operator(entry, parts, layout))
        save_csv(out/'groups.csv', all_parts)
        save_csv(out/'operators.csv', all_operators)
    if args.prepare_only:
        return
    if linear:
        report_linear(out, all_operators, manifest['block'], args.gbps, linear, records)
    elif compare:
        report_pv_comparison(out, all_operators)
    elif not args.operator:
        report_block(out, all_operators, manifest['block'], args.gbps)


if __name__ == '__main__':
    main()
