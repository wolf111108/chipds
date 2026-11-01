#!/usr/bin/env python3
"""Run a finite reproducible suite. Missing tools and failing RTL remain failures."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from sim_v2.run import SYSTEM_TESTS, UNITS


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--suite', choices=['portable', 'units', 'system', 'all'], default='portable')
    parser.add_argument('--rtl-sim', choices=['iverilog', 'verilator'], default='iverilog')
    parser.add_argument('--sim', choices=['vcs', 'xrun', 'questa', 'verilator'], default='vcs')
    parser.add_argument('--seeds', type=int, nargs='+', default=[1, 7, 42])
    parser.add_argument('--uvm-home')
    parser.add_argument('--p', type=int, default=8)
    parser.add_argument('--c', type=int, default=256)
    parser.add_argument('--jobs', type=int, default=20)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    if any(seed <= 0 for seed in args.seeds):
        parser.error('seeds must be positive')
    stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    out = (args.output or ROOT / f'sim_v2/out/regress_{args.suite}_{stamp}').resolve()
    out.mkdir(parents=True, exist_ok=True)
    jobs = []
    if args.suite in ('portable', 'all'):
        jobs += [('models', ['models']), ('dsp', ['dsp'])]
        jobs += [(f'bram_{seed}', ['bram', '--seed', str(seed), '--check-checker']) for seed in args.seeds]
        jobs += [(f'core_{seed}', ['core', '--seed', str(seed), '--check-checker']) for seed in args.seeds]
        jobs += [(f'quant_{seed}', ['quant', '--seed', str(seed), '--check-checker']) for seed in args.seeds]
    if args.suite in ('units', 'all'):
        jobs += [(f'{unit}_{seed}', ['uvm', '--target', 'units', '--test', f'v2_{unit}_test', '--seed', str(seed)])
                 for unit in UNITS for seed in args.seeds]
    if args.suite in ('system', 'all'):
        jobs += [('system_model', ['uvm', '--target', 'system', '--test', 'v2_system_model_selftest'])]
        jobs += [(f'system_{name}_{seed}', ['uvm', '--target', 'system', '--test', f'v2_system_{name}_test', '--seed', str(seed)])
                 for name in SYSTEM_TESTS for seed in args.seeds]
    results = []
    for name, flags in jobs:
        summary_file = out / name / 'summary.json'
        # A failed parser/tool launch must not reuse a previous run's receipt.
        summary_file.unlink(missing_ok=True)
        command = [sys.executable, str(ROOT / 'sim_v2/run.py'), *flags, '--output', str(out / name),
                   '--sim', args.sim, '--rtl-sim', args.rtl_sim, '--p', str(args.p), '--c', str(args.c), '--jobs', str(args.jobs)]
        if args.uvm_home:
            command += ['--uvm-home', args.uvm_home]
        if args.dry_run:
            command += ['--dry-run']
        code = subprocess.run(command, cwd=ROOT, check=False).returncode
        record = json.loads(summary_file.read_text()) if summary_file.exists() else {'status': 'failed', 'error': 'missing receipt'}
        results.append({'name': name, 'exit_code': code, 'status': record['status'], 'summary': str(summary_file.relative_to(out))})
        print(f'{name}: {record["status"]}', flush=True)
    counts = {state: sum(result['status'] == state for result in results)
              for state in ('passed', 'failed', 'tool_missing', 'planned')}
    expected_status = 'planned' if args.dry_run else 'passed'
    success = all(result['exit_code'] == 0 and result['status'] == expected_status for result in results)
    report = {'suite': args.suite, 'seeds': args.seeds, 'counts': counts, 'results': results,
              'status': expected_status if success else 'failed'}
    (out / 'regression.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(counts))
    print(f'Regression: {out / "regression.json"}')
    return int(not success)


if __name__ == '__main__':
    raise SystemExit(main())


