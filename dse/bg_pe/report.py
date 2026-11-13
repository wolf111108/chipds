#!/usr/bin/env python3
"""Join actual Vivado reports with the generated plan. Missing values stay missing."""
import argparse
import csv
import json
from pathlib import Path


def number(x):
    if x is None or str(x).strip() in ('', 'NA') or str(x).startswith('<'):
        return None
    return float(x)


def reduction(base, value):
    a, b = number(base), number(value)
    return 'NA' if a is None or b is None or a == 0 else f'{100*(a-b)/a:.2f}'


def load_csvs(paths, stage=None):
    result = {}
    environment = None
    for path in paths:
        with path.open() as f:
            for row in csv.DictReader(f):
                if stage and row.get('stage') != stage:
                    continue
                if not row:
                    continue
                env = (row['part'], float(row['period_ns']))
                if environment is not None and env != environment:
                    raise ValueError('cannot merge different parts/clock periods')
                environment = env
                if row['case'] in result and result[row['case']] != row:
                    raise ValueError(f"conflicting repeated case {row['case']}")
                result[row['case']] = row
    return result, environment


def normalized_work(row):
    """Dense operation equivalents. Includes four activation BGs per A8."""
    energy = number(row['dynamic_pj_per_product'])
    for weight_bits in (4, 8):
        groups = max(1, weight_bits//row['wb'])
        factor = 4*groups
        label = f'a8w{weight_bits}'
        row[label+'_dense_mac_per_cycle'] = row['products_per_cycle']/factor
        row[label+'_dynamic_pj_per_mac_equivalent'] = 'NA' if energy is None else f'{energy*factor:.4f}'


def write_horizontal(rows, directory):
    fields = ('name', 'part', 'period_ns', 'stage', 'activity_model', 'wb', 'strategy', 'status', 'dsp48e1', 'lut_cells', 'ff_cells',
              'slice_sites', 'dynamic_w', 'device_static_w', 'total_on_chip_w',
              'dynamic_pj_per_product', 'a8w4_dense_mac_per_cycle',
              'a8w8_dense_mac_per_cycle', 'a8w4_dynamic_pj_per_mac_equivalent',
              'a8w8_dynamic_pj_per_mac_equivalent', 'setup_slack_ns', 'hold_slack_ns', 'timing')
    lines = ['# W8 / W4 / W2 comparison', '',
             'Values come from entire implemented arrays at the same capacity and boundary.',
             'Dense A8 equivalents assume four activation BGs and no zero skipping or bubbles.',
             'Energy equivalents cover only the selected boundary, with weight-BG merge excluded.',
             'Vectorless energy uses generic activity; compare actual W4/W8 workloads with matching traces.',
             'Environment: '+', '.join(sorted({f"{x['part']} / {x['period_ns']} ns / {x['stage']} / {x['activity_model']}" for x in rows if x['status']=='MEASURED'})), '']
    groups = sorted({(r['boundary'], r['r'], r['c'], r['gate']) for r in rows})
    for boundary, r, c, gate in groups:
        group = [x for x in rows if (x['boundary'], x['r'], x['c'], x['gate']) == (boundary, r, c, gate)]
        if {x['wb'] for x in group} != {2, 4, 8}:
            continue
        lines += [f'## {boundary} / A{r} x W{c} / gate={gate}', '',
                  '| WB | Strategy | Status | DSP | LUT | FF | Slice | Dynamic W | pJ/BG | A8W4 MAC/cycle | A8W8 MAC/cycle | pJ/A8W8 equivalent | Setup ns | Hold ns | Timing |',
                  '|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|']
        for x in sorted(group, key=lambda x: (-x['wb'], x['strategy'])):
            keys = ('wb','strategy','status','dsp48e1','lut_cells','ff_cells','slice_sites',
                    'dynamic_w','dynamic_pj_per_product','a8w4_dense_mac_per_cycle',
                    'a8w8_dense_mac_per_cycle','a8w8_dynamic_pj_per_mac_equivalent',
                    'setup_slack_ns','hold_slack_ns','timing')
            lines.append('| '+' | '.join(str(x[k]) for k in keys)+' |')
        lines.append('')
    (directory/'horizontal.md').write_text('\n'.join(lines)+'\n')
    with (directory/'horizontal.csv').open('w') as f:
        writer = csv.DictWriter(f, fieldnames=('boundary','r','c','gate',*fields), extrasaction='ignore')
        writer.writeheader()
        writer.writerows(sorted(rows, key=lambda x:(x['boundary'],x['r'],x['c'],x['gate'],-x['wb'],x['strategy'])))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest', type=Path)
    p.add_argument('--summary', type=Path, nargs='*', default=[])
    p.add_argument('--power', type=Path, nargs='*', default=[])
    p.add_argument('--stage', choices=['synth', 'route'], default='route')
    p.add_argument('--out', type=Path, required=True)
    p.add_argument('--cases-file', type=Path, help='one selected top per line, as emitted by run_dse.tcl')
    p.add_argument('--require-complete', action='store_true')
    p.add_argument('--scope', choices=['all', 'micro', 'array'], default='all')
    p.add_argument('--boundary', choices=['all', 'products', 'accumulate', 'mixed', 'full'], default='all')
    args = p.parse_args()
    manifest = json.loads(args.manifest.read_text())
    for path in [*args.summary, *args.power]:
        provenance = next((parent/'manifest.json' for parent in list(path.parents)[:4]
                           if (parent/'manifest.json').is_file()), None)
        if provenance is None:
            raise ValueError(f'missing source manifest beside {path}')
        if json.loads(provenance.read_text())['source_sha256'] != manifest['source_sha256']:
            raise ValueError(f'different RTL/generator version in {path}')
        activity = path.parent/'activity.json'
        if activity.is_file() and json.loads(activity.read_text())['source_sha256'] != manifest['source_sha256']:
            raise ValueError(f'different RTL/generator version in activity {path}')
    resource, env = load_csvs(args.summary, args.stage)
    power, penv = load_csvs(args.power)
    if env and penv and env != penv:
        raise ValueError('resource and power part/period mismatch')
    specs = {s['name']: s for s in manifest['cases']}
    for name, measurement in [*resource.items(), *power.items()]:
        if name not in specs:
            raise ValueError(f'unknown case {name}')
        if int(measurement['products_per_cycle']) != specs[name]['products_per_cycle']:
            raise ValueError(f'throughput mismatch {name}')
        if int(measurement['dsp48e1']) != specs[name]['expected_dsp']:
            raise ValueError(f'DSP count mismatch {name}')
    # Do not compare SAIF runs with different workloads or vectorless runs.
    profiles = {v.get('activity_model', '') for v in power.values()}
    if len(profiles) > 1:
        raise ValueError('mixed activity profiles: make separate tables')
    selected = set(args.cases_file.read_text().split()) if args.cases_file else set(specs)
    if selected-set(specs):
        raise ValueError('unknown selected cases')
    baselines = {(s['wb'], s['r'], s['c'], s['boundary'], s['gate']): s['name']
                 for s in specs.values() if s['strategy'] == 'soft'}
    rows = []
    for name, s in specs.items():
        if name not in selected:
            continue
        if args.scope != 'all' and s['scope'] != args.scope:
            continue
        if args.boundary != 'all' and s['boundary'] != args.boundary:
            continue
        m, q = resource.get(name, {}), power.get(name, {})
        baseline = baselines[(s['wb'], s['r'], s['c'], s['boundary'], s['gate'])]
        bm, bp = resource.get(baseline, {}), power.get(baseline, {})
        row = {k: s[k] for k in ('name', 'scope', 'boundary', 'wb', 'r', 'c', 'strategy', 'gate', 'products_per_cycle', 'expected_dsp', 'soft_products')}
        for field in ('part', 'period_ns', 'stage'):
            row[field] = m.get(field, 'NA')
        row['status'] = 'MEASURED' if m else 'PENDING'
        for field in ('dsp48e1', 'lut_cells', 'ff_cells', 'slice_sites', 'carry4', 'srl_cells', 'setup_slack_ns', 'hold_slack_ns', 'reg_setup_ns', 'reg_hold_ns'):
            row[field] = m.get(field, 'NA')
        for field in ('dynamic_w', 'device_static_w', 'total_on_chip_w', 'dynamic_pj_per_product', 'activity_model'):
            row[field] = q.get(field, 'NA')
        for label, field in (('lut', 'lut_cells'), ('ff', 'ff_cells'), ('slice', 'slice_sites')):
            row[label+'_reduction_pct'] = reduction(bm.get(field), m.get(field))
        row['dynamic_reduction_pct'] = reduction(bp.get('dynamic_w'), q.get('dynamic_w'))
        slacks = [number(m.get(k)) for k in ('setup_slack_ns', 'hold_slack_ns')]
        row['timing'] = 'OPEN' if any(v is None for v in slacks) else ('PASS' if min(slacks) >= 0 else 'FAIL')
        normalized_work(row)
        rows.append(row)
    if args.require_complete and any(r['status'] != 'MEASURED' or r['dynamic_w'] == 'NA' for r in rows):
        raise ValueError('missing measured resources or power; refusing complete comparison')
    if not rows:
        raise ValueError('selection contains no cases')
    args.out.mkdir(parents=True, exist_ok=True)
    with (args.out/'comparison.csv').open('w') as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    lines = ['# BG PE comparison', '',
             'R = activation BG lanes; C = weight BG lanes. Capacity is BG partial products/cycle.',
             'Positive reduction means a saving versus the same precision/geometry/boundary/gating soft baseline.',
             'Expected DSP is a structural count. LUT/FF/Slice/power cells are populated only from Vivado reports.',
             'Timing PASS here covers reported setup/hold; check unconstrained paths and DRC before declaring closure.', '']
    groups = sorted({(r['wb'], r['boundary'], r['r'], r['c']) for r in rows})
    for wb, boundary, r, c in groups:
        lines += [f'## W{wb} BG / {boundary} / A{r} × W{c} = {r*c}', '',
                  '| Strategy | Gate | DSP expected/measured | Soft products | LUT / reduce% | FF / reduce% | Slice / reduce% | Dynamic W | pJ/BG product | Timing |',
                  '|---|---:|---:|---:|---:|---:|---:|---:|---:|---|']
        for row in rows:
            if (row['wb'], row['boundary'], row['r'], row['c']) != (wb, boundary, r, c):
                continue
            x = row
            lines.append(f"| {x['strategy']} | {x['gate']} | {x['expected_dsp']} / {x['dsp48e1']} | {x['soft_products']} | {x['lut_cells']} / {x['lut_reduction_pct']} | {x['ff_cells']} / {x['ff_reduction_pct']} | {x['slice_sites']} / {x['slice_reduction_pct']} | {x['dynamic_w']} | {x['dynamic_pj_per_product']} | {x['timing']} |")
        lines.append('')
    (args.out/'comparison.md').write_text('\n'.join(lines))
    write_horizontal(rows, args.out)
    print(args.out/'comparison.md')
    print(args.out/'horizontal.md')


if __name__ == '__main__':
    main()
