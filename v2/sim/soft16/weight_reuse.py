"""Compare W reload and seven-way W residency on one synthetic gate projection."""
import argparse
import json
import re
from pathlib import Path

import numpy as np

from bg_extremes import generate_ia
from measure import CLOCK_PERIOD_NS, command, compile_replay, digest, plusargs, save_csv
from run import make_reference

M, K, N = 50, 720, 2048
P, C, LANES = 8, 256, 64
M_BLOCKS = (M + P - 1) // P
N_BLOCKS = N // C
TILES = M_BLOCKS * N_BLOCKS
RATE = 16
FILES = ('act.mem', 'weight.mem', 'resident_w.mem', 'plane.mem')


def mem_text(rows):
    return ''.join(row[::-1].tobytes().hex() + '\n' for row in rows)


def prepare(root, seed, sparsity):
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
        for _ in range(N_BLOCKS):
            weights = mem_text(rng.integers(256, size=(K, C//2), dtype=np.uint8))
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


def measure(root, sim):
    data = json.loads((root/'inputs.json').read_text())
    if data['shape'] != [M,K,N] or any(digest(root/f) != data['sha256'][f] for f in FILES):
        raise ValueError('input shape or file digest mismatch')
    work = root/'compile'
    work.mkdir(exist_ok=True)
    run = compile_replay(work, K, LANES, sim, ia_window=True)
    rows = []
    reload_cycles = {}
    for schedule, reuse, weights in [('reload', 1, 'weight.mem'), ('resident', M_BLOCKS, 'resident_w.mem')]:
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
            command([*run, *plusargs(TILES, mode, target, RATE), f'+reuse_tiles={reuse}'],
                    out, out/'rtl.log')
            log = (out/'rtl.log').read_text()
            match = re.search(r'^INPUT_WRITES ia=(\d+) weight=(\d+)$',log,re.M)
            if 'BW_PASS' not in log.splitlines() or not match:
                raise ValueError(f'missing scoreboard or input counters in {out}')
            ia, w = map(int, match.groups())
            start,end,issues,compute,drain,load,ctrl,lc,ld,writes = map(int,(out/'metrics.txt').read_text().split())
            cycles = end-start
            nbytes = 128*(ia+w)
            if (issues != target or ia != TILES*(K//16) or writes != w or w != TILES//reuse*K
                    or cycles != compute+drain+load+ctrl or lc <= 0 or cycles*RATE*CLOCK_PERIOD_NS < nbytes):
                raise ValueError(f'inconsistent counts in {out}')
            if name == 'dense':
                dense_cycles = cycles
            if schedule == 'reload':
                reload_cycles[name] = cycles
            latency_ns = cycles*CLOCK_PERIOD_NS
            row = dict(schedule=schedule, mode=name, tiles=TILES, gbps=RATE, bg_percent=data['bg_percent'],
                       cycles=cycles, latency_ms=latency_ns/1e6, issues=issues,
                       compute_cycles=compute, drain_cycles=drain, load_only_cycles=load,
                       control_cycles=ctrl, load_compute_overlap=lc, load_drain_overlap=ld,
                       ia_writes=ia, weight_writes=w, ia_bytes=128*ia, weight_bytes=128*w,
                       input_bytes=nbytes, pe_util_pct=100*issues/cycles,
                       throughput_gmac_s=M*K*N/latency_ns, speedup_vs_dense=dense_cycles/cycles,
                       speedup_vs_reload=reload_cycles[name]/cycles)
            rows.append(row)
            print(f'{schedule} {name}: {cycles} cycles, {w} W writes, {nbytes} input bytes', flush=True)
    save_csv(root/'metrics.csv', rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    stages = parser.add_subparsers(dest='stage', required=True)
    p = stages.add_parser('prepare')
    p.add_argument('out', type=Path)
    p.add_argument('--seed', type=int, default=20261130)
    p.add_argument('--bg-percent', type=float, default=90.58)
    p = stages.add_parser('rtl')
    p.add_argument('out', type=Path)
    p.add_argument('--sim', choices=('vcs','iverilog'), default='vcs')
    args = parser.parse_args()
    if args.stage == 'prepare':
        prepare(args.out.resolve(), args.seed, args.bg_percent)
    else:
        measure(args.out.resolve(), args.sim)


if __name__ == '__main__':
    main()
