"""Replay the three L64 ablations at P10/C256 on sampled SmolVLA and synthetic pi05."""
import argparse
from pathlib import Path
import subprocess
import sys

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
sys.path.insert(0, str(SCRIPT_DIR))
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from pi05_block import DEFAULT_PREFIX, run_pi05

SAMPLES = REPO_ROOT / 'data/2026-12-01_phaseQ_block-bg/candidates/expert'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path, help='fresh output directory')
    parser.add_argument('--workload', choices=('both', 'smolvla', 'pi05'), default='both')
    parser.add_argument('--samples', type=Path, default=SAMPLES, help='sampled SmolVLA Expert manifest directory')
    parser.add_argument('--sim', choices=('vcs', 'verilator', 'iverilog'), default='vcs')
    parser.add_argument('--gbps', type=int, default=16)
    parser.add_argument('--prefix-tokens', type=int, default=DEFAULT_PREFIX, help='physical pi05 prefix KV length')
    parser.add_argument('--seed', type=int, default=20261203, help='pi05 synthetic tensor seed')
    parser.add_argument('--prepare-only', action='store_true', help='validate full vectors and integer goldens only')
    args = parser.parse_args()
    if args.gbps < 1 or args.prefix_tokens < 0 or args.seed < 0:
        parser.error('require positive --gbps and nonnegative --prefix-tokens and --seed')
    if args.workload != 'pi05' and not (args.samples/'manifest.json').is_file():
        parser.error(f'missing {args.samples}/manifest.json; supply --samples or select --workload pi05')
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    if args.workload != 'pi05':
        cmd = [sys.executable, str(REPO_ROOT / 'v2/sim/soft16/block_runner.py'), '--block', '--array', '10x256',
               '--samples', str(args.samples), '--out', str(out / 'smolvla'), '--gbps', str(args.gbps), '--sim', args.sim]
        if args.prepare_only:
            cmd.append('--prepare-only')
        subprocess.run(cmd, check=True)
    if args.workload != 'smolvla':
        run_pi05(out/'pi05', args.prefix_tokens, args.seed, args.gbps, args.sim, args.prepare_only)


if __name__ == '__main__':
    main()
