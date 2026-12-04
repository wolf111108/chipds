"""Six 16 GB/s BG50 runs: W reload, W residency and W residency with ACC snapshots."""
import argparse
import hashlib
import json
import tempfile
from contextlib import ExitStack
from itertools import islice
from pathlib import Path
import sys

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
sys.path.insert(0, str(SCRIPT_DIR))
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from replay_lib import digest, save_csv
from run import ROOT, make_reference
from weight_reuse import (C, FILES, K, LANES, M, M_BLOCKS, N, N_BLOCKS, P, TILES,
                          build, measure, prepare)

PUBLISHED = ROOT / 'experiments/2026-11-26_phaseP_p8c256-soft16-baseline/evidence/soft16_l64_a4d9244/workload.json'
OPERANDS = ('act.mem', 'weight.mem')
PLANE_ROWS = 4*P*(C//LANES)


def read_tile(stream, rows):
    data = list(islice(stream, rows))
    if len(data) != rows:
        raise ValueError(f'short tile in {stream.name}')
    return b''.join(data)


def reorder_step(af, wf, ao, wo, resident):
    # The archived order is (m,n). Store the unique blocks for this step only.
    activations = []
    weights = []
    for m in range(M_BLOCKS):
        for n in range(N_BLOCKS):
            a, w = read_tile(af, K), read_tile(wf, K)
            if n == 0:
                activations.append(a)
            elif a != activations[m]:
                raise ValueError(f'IA varies with output column block at m={m}, n={n}')
            if m == 0:
                weights.append(w)
            elif w != weights[n]:
                raise ValueError(f'W varies across token blocks at m={m}, n={n}')
    # All six cases use (n,m). Only the resident file omits the six repeated W loads.
    for w in weights:
        resident.write(w)
        for a in activations:
            ao.write(a)
            wo.write(w)


def original_plane_digest(path, steps):
    """Hash the new reference in historical tile order to compare full-trace goldens."""
    checksum = hashlib.sha256()
    with path.open('rb') as stream:
        for _ in range(steps):
            tiles = [read_tile(stream, PLANE_ROWS) for _ in range(TILES)]
            for m in range(M_BLOCKS):
                for n in range(N_BLOCKS):
                    checksum.update(tiles[n*M_BLOCKS+m])
        if stream.read(1):
            raise ValueError('surplus reference tile')
    return checksum.hexdigest()


def prepare_historical(out, replay, steps):
    source = replay/'sim' if (replay/'sim/act.mem').is_file() else replay
    archive = json.loads(PUBLISHED.read_text())
    sha = {f:digest(source/f) for f in OPERANDS}
    if any(sha[f] != archive['sha256'][f] for f in OPERANDS):
        raise ValueError(f'{source}: operands differ from the published seed-42 Phase P BG50 replay')
    with ExitStack() as stack:
        af, wf = [stack.enter_context((source/f).open('rb')) for f in OPERANDS]
        ao, wo, resident = [stack.enter_context((out/f).open('wb')) for f in (*OPERANDS,'resident_w.mem')]
        for _ in range(steps):
            reorder_step(af, wf, ao, wo, resident)
        if steps*TILES == archive['tiles'] and (af.read(1) or wf.read(1)):
            raise ValueError('surplus archived operands')
    tiles = TILES*steps
    skip = make_reference(out, K, tiles, lanes=LANES)
    issues = [4*K*tiles, skip]
    if skip*2 != issues[0]:
        raise ValueError(f'expected 50% shared BG zero groups, got {issues}')
    if tiles == archive['tiles']:
        if issues != archive['issues'] or original_plane_digest(out/'plane.mem', steps) != archive['sha256']['plane.mem']:
            raise ValueError('reference disagrees with the published ten-step BG50 replay')
    return dict(shape=[M,K,N], steps=steps, tiles=tiles, source='phasep_bg50',
                source_sha256=sha, seed=archive['bg_injection']['seed'], step_indices=list(range(steps)),
                bg_percent=100*(1-skip/issues[0]), issues=issues,
                sha256={f:digest(out/f) for f in FILES})


def prepare_average(root, replay, matched_suite, all_steps):
    if root.exists():
        raise FileExistsError(f'choose a new output directory: {root}')
    root.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root.parent) as tmp:
        staged = Path(tmp)/'average'
        if matched_suite:
            if all_steps:
                raise ValueError('--all-steps applies to the historical Phase P replay')
            high = matched_suite/'high'
            parent = json.loads((high/'inputs.json').read_text())
            weights = high/'resident_w.mem'
            if digest(weights) != parent['sha256'][weights.name]:
                raise ValueError('resident weight digest differs from the endpoint manifest')
            prepare(staged, parent['seed'], 50.0, weight_source=weights)
            info = json.loads((staged/'inputs.json').read_text())
            info.update(source='matched_synthetic', steps=1, tiles=TILES)
        else:
            staged.mkdir()
            info = prepare_historical(staged, replay, 10 if all_steps else 1)
        (staged/'inputs.json').write_text(json.dumps(info, indent=2)+'\n')
        staged.rename(root)
    print(f"Prepared {info['source']}: {info['tiles']} tiles, "
          f"{info['bg_percent']:.4f}% BG, dense/skip issues={info['issues']}", flush=True)


def rtl(root, sim):
    data = json.loads((root/'inputs.json').read_text())
    steps = data['steps']
    tiles = steps*TILES
    if (steps not in (1,10) or tiles != data['tiles'] or data['bg_percent'] != 50.0
            or data['issues'] != [4*K*tiles, 2*K*tiles]):
        raise ValueError('expected a verified 50% gate projection input')
    serial = build(root/'compile_serial', sim)
    snapshot = build(root/'compile_snapshot', sim, snapshot=True)
    rows = measure(root, serial, snapshot, steps=steps)
    rows = [dict(profile='average', source=data['source'], steps=steps, **row) for row in rows]
    save_csv(root/'metrics.csv', rows)
    print('schedule             dense cycles   skip cycles   dense/skip')
    for dense, skip in zip(rows[::2], rows[1::2]):
        print(f"{dense['schedule']:18} {dense['cycles']:12d} {skip['cycles']:13d} "
              f"{skip['speedup_vs_dense']:10.4f}x")
    print(f"All six BG50 runs passed. {root/'metrics.csv'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    stages = parser.add_subparsers(dest='stage', required=True)
    prep = stages.add_parser('prepare')
    prep.add_argument('out', type=Path)
    inputs = prep.add_mutually_exclusive_group()
    inputs.add_argument('--replay', type=Path, default=Path('build/bg50'),
                        help='archived BG50 replay or soft16 workload directory')
    inputs.add_argument('--matched-suite', type=Path, help='use synthetic IA and the completed low/high suite weights')
    prep.add_argument('--all-steps', action='store_true', help='run all ten historical steps, default is step 0')
    run = stages.add_parser('rtl')
    run.add_argument('out', type=Path)
    run.add_argument('--sim', choices=('vcs','iverilog'), default='vcs')
    args = parser.parse_args()
    if args.stage == 'prepare':
        prepare_average(args.out.resolve(), args.replay, args.matched_suite, args.all_steps)
    else:
        rtl(args.out.resolve(), args.sim)


if __name__ == '__main__':
    main()
