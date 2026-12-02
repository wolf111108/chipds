"""Replay a controlled BG sparsity sweep on the 8x256 Expert gate projection."""
import argparse
import csv
import json
import tempfile
from pathlib import Path

from bg_extremes import TARGETS
from measure import CLOCK_PERIOD_NS, save_csv
from run import ROOT
from weight_reuse import (K, M, M_BLOCKS, N, N_BLOCKS, build, measure, prepare)

PERCENTAGES = tuple(range(10, 91, 5))
GROUPS = M_BLOCKS * K * 4
MACS = M * K * N
ARCHIVE = ROOT / 'v2/docs/evidence/gate_snapshot_bg50_35238ba/matched-suite/inputs.json'
# Each non-dense curve uses the same dense/reload reference in the ablation plot.
CURVES = {
    'reload': ('Skip', '#276C84', 'o'),
    'resident': ('Skip + W reuse', '#AB575B', 's'),
    'snapshot_reload': ('Skip + snapshot', '#745E9E', '^'),
    'snapshot_resident': ('Skip + snapshot + W reuse', '#407C55', 'D'),
}


def check_point(area, percent, archive):
    data = json.loads((area / 'inputs.json').read_text())
    zeros = GROUPS * percent // 100
    if (data['shape'] != [M, K, N] or data['seed'] != archive['seed']
            or data['unique_bg_groups'] != GROUPS or data['unique_zero_groups'] != zeros
            or data['bg_percent'] != percent or zeros * 100 != GROUPS * percent
            or data['issues'] != [GROUPS * N_BLOCKS, (GROUPS - zeros) * N_BLOCKS]
            or data['sha256']['resident_w.mem'] != archive['sha256']['resident_w.mem']):
        raise ValueError(f'{area}: gate shape, shared weights or BG counts differ from the sweep')
    if percent == 50 and data['sha256'] != archive['sha256']:
        raise ValueError(f'{area}: BG50 operands or golden differ from the historical matched suite')


def prepare_sweep(root, archive):
    vectors = root / 'vectors'
    if vectors.exists():
        for percent in PERCENTAGES:
            check_point(vectors / str(percent), percent, archive)
        return
    # The legacy suite draws its shared W after generating IA at the high endpoint.
    # Keep that RNG history so the 50% control reproduces all four archived digests.
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        stage = Path(tmp) / 'vectors'
        anchor = Path(tmp) / 'legacy_high'
        prepare(anchor, archive['seed'], TARGETS['table-extrema'][1] / 100)
        for percent in PERCENTAGES:
            area = stage / str(percent)
            prepare(area, archive['seed'], percent, weight_source=anchor / 'resident_w.mem')
            check_point(area, percent, archive)
        stage.rename(vectors)


def run_sweep(root, sim, archive):
    serial = build(root / 'compile_serial', sim)
    snapshot = build(root / 'compile_snapshot', sim, snapshot=True)
    rows = []
    for percent in PERCENTAGES:
        area = root / 'vectors' / str(percent)
        check_point(area, percent, archive)
        measured = measure(area, serial, snapshot, snapshot_reload=True)
        for row in measured:
            row.update(target_percent=percent, logical_macs=MACS,
                       throughput_gops=2 * MACS / (row['cycles'] * CLOCK_PERIOD_NS))
        save_csv(area / 'metrics.csv', measured)
        rows.extend(measured)
    validate_grid(rows)
    tmp = root / 'metrics.tmp.csv'
    save_csv(tmp, rows)
    tmp.replace(root / 'metrics.csv')


def validate_grid(rows):
    expected = {(p, s, m) for p in PERCENTAGES for s in CURVES for m in ('dense', 'skip')}
    actual = {(int(r['target_percent']), r['schedule'], r['mode']) for r in rows}
    if len(rows) != len(expected) or actual != expected:
        raise ValueError('expected exactly 17 BG points x 4 schedules x dense/skip')
    for r in rows:
        if float(r['bg_percent']) != int(r['target_percent']):
            raise ValueError('measured and requested BG sparsity differ')


def plot_sweep(root):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    from matplotlib.ticker import MaxNLocator

    with (root / 'metrics.csv').open(newline='') as stream:
        rows = list(csv.DictReader(stream))
    validate_grid(rows)
    by_case = {(int(r['target_percent']), r['schedule'], r['mode']): r for r in rows}
    charts = [
        ('speedup_vs_dense', 'Skip speedup vs. dense with same schedule (×)'),
        ('speedup_vs_reload_dense', 'Speedup vs. dense reload (×)'),
        ('throughput_gops', 'Effective throughput (GOPS at 200 MHz)'),
    ]
    for metric, label in charts:
        fig, ax = plt.subplots(figsize=(7.6, 4.6), constrained_layout=True)
        for schedule, (legend, color, marker) in CURVES.items():
            points = [by_case[p, schedule, 'skip'] for p in PERCENTAGES]
            ax.plot([float(r['bg_percent']) for r in points], [float(r[metric]) for r in points],
                    label=legend, color=color, marker=marker, markersize=4)
        if metric == 'speedup_vs_dense':
            ax.axhline(1, label='Matched dense reference', color='#505050', linestyle='--')
        else:
            base = [float(by_case[p, 'reload', 'dense'][metric]) for p in PERCENTAGES]
            ax.plot(PERCENTAGES, base, label='Dense reload', color='#505050', linestyle='--')
        ax.set(xlabel='Shared zero BG groups (%)', ylabel=label, xticks=PERCENTAGES)
        ax.yaxis.set_major_locator(MaxNLocator(nbins=8))
        ax.grid(axis='y', alpha=0.24)
        ax.legend(frameon=False, fontsize=9)
        for ext in ('svg', 'png'):
            fig.savefig(root / f'{metric}.{ext}', dpi=200)
        plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=Path('build/gate-sparsity-sweep'))
    parser.add_argument('--stage', choices=('all', 'prepare', 'rtl', 'plot'), default='all')
    parser.add_argument('--sim', choices=('vcs', 'iverilog'), default='vcs')
    args = parser.parse_args()
    root = args.out.resolve()
    if args.stage in ('all', 'prepare', 'rtl'):
        archive = json.loads(ARCHIVE.read_text())
        root.mkdir(parents=True, exist_ok=True)
        if args.stage in ('all', 'prepare'):
            prepare_sweep(root, archive)
        if args.stage in ('all', 'rtl'):
            run_sweep(root, args.sim, archive)
            print(f'Passed {len(PERCENTAGES) * len(CURVES) * 2} RTL runs: {root / "metrics.csv"}')
    if args.stage in ('all', 'plot'):
        plot_sweep(root)


if __name__ == '__main__':
    main()
