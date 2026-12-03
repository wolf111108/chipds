#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'HELP'
Usage: bash v2/scripts/run_phaseq_block.sh [--compare] OUT [--samples DIR]
          [--sim vcs|iverilog|verilator] [--gbps N] [--profile NAME]
          [--pv-layout paired|serial] [--prepare-only]

Run the 10x256 array on the complete Expert block GEMM suite. The default
capture is data/2026-12-01_phaseQ_block-bg/candidates/expert (manifest.json
and nine NPZ files). Default settings are VCS, 16 GB/s, paired PV and all
three profiles. OUT must be a new directory. With --compare, the historical 8x256 and 10x128 arrays
use the same settings and write OUT/{8x256,10x128}/block.csv plus
OUT/comparison.csv. A speedup above 1 favors 10x128.
HELP
}

if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage; exit 0; fi
compare=0
if [[ ${1:-} == --compare ]]; then compare=1; shift; fi
if [[ $# == 0 || $1 == -* ]]; then usage >&2; exit 2; fi
out=$1
shift
sim_dir="$(cd "$(dirname "$0")/../sim/soft16" && pwd)"
if (( ! compare )); then
    exec python3 "$sim_dir/phaseq_expert.py" "$@" --block --array 10x256 --out "$out"
fi

mkdir -p "$(dirname "$out")"
mkdir "$out"
for shape in 8x256 10x128; do
    python3 "$sim_dir/phaseq_expert.py" "$@" --block --array "$shape" --out "$out/$shape"
done
for arg in "$@"; do
    if [[ $arg == --prepare-only ]]; then exit 0; fi
done

python3 - "$sim_dir" "$out" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from phaseq_expert import compare_arrays

out = Path(sys.argv[2])
compare_arrays(out)
print((out/'comparison.csv').read_text(), end='')
PY
