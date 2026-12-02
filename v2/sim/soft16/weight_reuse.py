"""Measure W residency and optional ACC snapshots on a synthetic gate projection."""
import argparse
import json
import re
from pathlib import Path

import numpy as np

from bg_extremes import TARGETS, generate_ia
from measure import CLOCK_PERIOD_NS, command, compile_replay, digest, plusargs, save_csv
from run import directed, make_reference

M, K, N = 50, 720, 2048
P, C, LANES = 8, 256, 64
M_BLOCKS = (M + P - 1) // P
N_BLOCKS = N // C
TILES = M_BLOCKS * N_BLOCKS
RATE = 16
FILES = ('act.mem', 'weight.mem', 'resident_w.mem', 'plane.mem')


def mem_text(rows):
    return ''.join(row[::-1].tobytes().hex() + '\n' for row in rows)


def prepare(root, seed, sparsity, weight_source=None):
    if not 0 <= sparsity <= 100:
        raise ValueError('BG sparsity must be in [0,100]')
    root.mkdir(parents=True, exist_ok=False)
    rng = np.random.default_rng(seed)
    groups = M_BLOCKS * K * 4
    count = round(groups * sparsity / 100)
    zero = np.zeros(groups, dtype=bool)
    zero[rng.permutation(groups)[:count]] = True
    activations = []
    for m, mask in enumerate(zero.reshape(M_BLOCKS, K, 4)):
        valid = min(P, M - m * P)
        rows = np.zeros((K, P), dtype=np.int8)
        rows[:, :valid] = generate_ia(rng, mask, tokens=valid)
        activations.append(mem_text(rows))

    # Both schedules compute exactly the same (n block, m block) sequence.
    # The resident input contains one physical copy of each W block.
    with (root/'act.mem').open('w') as af, (root/'weight.mem').open('w') as wf, \
            (root/'resident_w.mem').open('w') as unique:
        shared_rows = weight_source.read_text().splitlines(keepends=True) if weight_source else None
        if shared_rows is not None and len(shared_rows) != N_BLOCKS*K:
            raise ValueError('invalid shared W block count')
        for n in range(N_BLOCKS):
            if shared_rows is None:
                weights = mem_text(rng.integers(256, size=(K, C//2), dtype=np.uint8))
            else:
                weights = ''.join(shared_rows[n*K:(n+1)*K])
            unique.write(weights)
            for act in activations:
                af.write(act)
                wf.write(weights)
    skip = make_reference(root, K, TILES, lanes=LANES)
    if skip != (groups-count)*N_BLOCKS:
        raise ValueError('A8 reference disagrees with BG mask')
    info = dict(shape=[M, K, N], seed=seed, bg_percent=100*count/groups,
                unique_bg_groups=groups, unique_zero_groups=count,
                issues=[4*K*TILES, skip], sha256={f:digest(root/f) for f in FILES})
    (root/'inputs.json').write_text(json.dumps(info, indent=2)+'\n')
    print(f'Prepared {TILES} tiles, {info["bg_percent"]:.4f}% zero BG', flush=True)


def build(work, sim, snapshot=False):
    work.mkdir(parents=True, exist_ok=True)
    return compile_replay(work, K, LANES, sim, ia_window=True, snapshot=snapshot)


def measure(root, serial_run, snapshot_run=None, steps=1, *, snapshot_reload=False):
    tiles = steps*TILES
    data = json.loads((root/'inputs.json').read_text())
    if data['shape'] != [M,K,N] or any(digest(root/f) != data['sha256'][f] for f in FILES):
        raise ValueError('input shape or file digest mismatch')
    schedules = [('reload', 1, 'weight.mem', serial_run), ('resident', M_BLOCKS, 'resident_w.mem', serial_run)]
    if snapshot_reload:
        if snapshot_run is None:
            raise ValueError('snapshot reload requires a snapshot build')
        schedules.append(('snapshot_reload', 1, 'weight.mem', snapshot_run))
    if snapshot_run is not None:
        schedules.append(('snapshot_resident', M_BLOCKS, 'resident_w.mem', snapshot_run))
    rows = []
    for schedule, reuse, weights, run in schedules:
        for mode, name in enumerate(('dense', 'skip')):
            out = root/schedule/name
            out.mkdir(parents=True, exist_ok=True)
            for dst, src in [('act.mem', 'act.mem'), ('plane.mem', 'plane.mem'), ('weight.mem', weights)]:
                link = out/dst
                if not link.exists():
                    link.symlink_to(root/src)
                elif not link.samefile(root/src):
                    raise ValueError(f'unexpected input link {link}')
            target = data['issues'][mode]
            command([*run, *plusargs(tiles, mode, target, RATE), f'+reuse_tiles={reuse}'],
                    out, out/'rtl.log')
            log = (out/'rtl.log').read_text()
            match = re.search(r'^INPUT_WRITES ia=(\d+) weight=(\d+)$',log,re.M)
            overlap = re.search(r'^OVERLAP compute_drain=(\d+) load_both=(\d+) blocked_snapshot=(\d+) stalled=(\d+)$', log, re.M)
            transfers = re.search(r'^CONCURRENT issues=(\d+) output_beats=(\d+)$', log, re.M)
            if 'BW_PASS' not in log.splitlines() or not all((match, overlap, transfers)):
                raise ValueError(f'missing scoreboard or input counters in {out}')
            ia, w = map(int, match.groups())
            cd, triple, blocked, stalls = map(int, overlap.groups())
            concurrent_issues, concurrent_beats = map(int, transfers.groups())
            start,end,issues,compute,drain,load,ctrl,lc,ld,writes = map(int,(out/'metrics.txt').read_text().split())
            cycles = end-start
            nbytes = 128*(ia+w)
            if (issues != target or ia != tiles*(K//16) or writes != w or w != tiles//reuse*K
                    or cycles != compute+drain-cd+load+ctrl or lc <= 0 or cycles*RATE*CLOCK_PERIOD_NS < nbytes
                    or (cd>0) != schedule.startswith('snapshot_') or cd>min(compute,drain)
                    or triple>min(cd,lc,ld) or max(concurrent_issues,concurrent_beats)>cd or stalls):
                raise ValueError(f'inconsistent counts in {out}')
            latency_ns = cycles*CLOCK_PERIOD_NS
            row = dict(schedule=schedule, mode=name, tiles=tiles, gbps=RATE, bg_percent=data['bg_percent'],
                       cycles=cycles, latency_ms=latency_ns/1e6, issues=issues,
                       compute_cycles=compute, drain_cycles=drain, load_only_cycles=load,
                       control_cycles=ctrl, load_compute_overlap=lc, load_drain_overlap=ld,
                       compute_drain_overlap=cd, load_compute_drain_overlap=triple,
                       exposed_drain_cycles=drain-cd, snapshot_wait_cycles=blocked,
                       issues_while_draining=concurrent_issues, beats_while_computing=concurrent_beats,
                       ia_writes=ia, weight_writes=w, ia_bytes=128*ia, weight_bytes=128*w,
                       input_bytes=nbytes, pe_util_pct=100*issues/cycles,
                       throughput_gmac_s=steps*M*K*N/latency_ns)
            rows.append(row)
            print(f'{schedule} {name}: {cycles} cycles, {w} W writes, {nbytes} input bytes', flush=True)
    cycles_by_case = {(r['schedule'], r['mode']): r['cycles'] for r in rows}
    for r in rows:
        cycles = r['cycles']
        r['speedup_vs_dense'] = cycles_by_case[r['schedule'], 'dense']/cycles
        r['speedup_vs_reload'] = cycles_by_case['reload', r['mode']]/cycles
        r['speedup_vs_serial_resident'] = cycles_by_case['resident', r['mode']]/cycles
        r['speedup_vs_reload_dense'] = cycles_by_case['reload', 'dense']/cycles
    return rows


def prepare_suite(root, seed):
    root.mkdir(parents=True, exist_ok=False)
    low, high = TARGETS['table-extrema']
    # Preserve the existing high-sparsity dataset for comparisons against its published baseline.
    prepare(root/'high', seed, high/100)
    prepare(root/'low', seed, low/100, weight_source=root/'high'/'resident_w.mem')


def backpressure_test(root, run):
    root.mkdir(parents=True, exist_ok=True)
    directed(root, K, 2)
    issues = make_reference(root, K, 2, lanes=LANES)
    command([*run, *plusargs(2, 1, issues, RATE), '+stall_first=512'], root, root/'rtl.log')
    if 'BW_PASS' not in (root/'rtl.log').read_text().splitlines():
        raise ValueError(f'snapshot backpressure regression failed in {root}')


def run_suite(root, sim):
    out = root/'metrics.csv'
    if out.exists():
        out.unlink()
    if digest(root/'low'/'resident_w.mem') != digest(root/'high'/'resident_w.mem'):
        raise ValueError('low/high must use identical weights')
    serial = build(root/'compile_serial', sim)
    snapshot = build(root/'compile_snapshot', sim, snapshot=True)
    backpressure_test(root/'backpressure', snapshot)
    rows = []
    for profile, bp in zip(('low', 'high'), TARGETS['table-extrema']):
        work = root/profile
        info = json.loads((work/'inputs.json').read_text())
        if info['unique_zero_groups'] != round(M_BLOCKS*K*4*bp/10000):
            raise ValueError(f'wrong BG endpoint in {work}')
        for row in measure(work, serial, snapshot):
            rows.append(dict(profile=profile, **row))
    save_csv(out, rows)
    print('profile   mode    serial reload   serial resident   snapshot resident   snapshot gain')
    for profile in ('low', 'high'):
        for mode in ('dense', 'skip'):
            by_schedule = {r['schedule']: r for r in rows if r['profile']==profile and r['mode']==mode}
            r = by_schedule['snapshot_resident']
            print(f"{profile:8}  {mode:5}   {by_schedule['reload']['cycles']:12d}   "
                  f"{by_schedule['resident']['cycles']:15d}   {r['cycles']:17d}   "
                  f"{r['speedup_vs_serial_resident']:.4f}x")
    print(f'Passed 12 workload runs plus backpressure regression. {out}', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    stages = parser.add_subparsers(dest='stage', required=True)
    p = stages.add_parser('prepare')
    p.add_argument('out', type=Path)
    p.add_argument('--seed', type=int, default=20261130)
    p.add_argument('--bg-percent', type=float, default=90.58)
    p = stages.add_parser('prepare-suite', help='build low/high BG endpoints with shared weights')
    p.add_argument('out', type=Path)
    p.add_argument('--seed', type=int, default=20261130)
    for stage in ('rtl', 'rtl-suite'):
        p = stages.add_parser(stage)
        p.add_argument('out', type=Path)
        p.add_argument('--sim', choices=('vcs','iverilog'), default='vcs')
    args = parser.parse_args()
    root = args.out.resolve()
    if args.stage == 'prepare':
        prepare(root, args.seed, args.bg_percent)
    elif args.stage == 'prepare-suite':
        prepare_suite(root, args.seed)
    elif args.stage == 'rtl-suite':
        run_suite(root, args.sim)
    else:
        save_csv(root/'metrics.csv', measure(root, build(root/'compile', args.sim)))


if __name__ == '__main__':
    main()
