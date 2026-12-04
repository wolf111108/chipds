"""Replay SmolVLA Expert block GEMMs from a Phase Q capture on the soft16 L64 RTL core."""
from pathlib import Path
import sys

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parents[2]
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from block_runner import (PROFILES, compare_arrays, report_block, report_linear,
                          report_operator, report_pv_comparison, run_captured_cli,
                          run_operator, write_json)
from run import ROOT

SAMPLES = ROOT / 'data/2026-12-01_phaseQ_block-bg/candidates/expert'

__all__ = [
    'PROFILES', 'SAMPLES', 'compare_arrays', 'report_block', 'report_linear',
    'report_operator', 'report_pv_comparison', 'run_operator', 'write_json',
]


def main(argv=None):
    # Preserve default --out behavior when omitted by legacy callers
    args = list(sys.argv[1:] if argv is None else argv)
    if '--out' not in args and '-h' not in args and '--help' not in args:
        default_out = REPO_ROOT / 'outputs/2026-12-01_phaseQ_smolvla-expert-8x256-vs-10x128/run'
        args.extend(['--out', str(default_out)])
    run_captured_cli(default_samples=SAMPLES, argv=args)


if __name__ == '__main__':
    main()
