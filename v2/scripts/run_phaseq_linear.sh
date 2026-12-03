#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Usage: bash v2/scripts/run_phaseq_linear.sh [--compare] OUT [--samples DIR] [--array 8x256|10x128|10x256] [--sim vcs|iverilog|verilator] [--gbps N]"
}
compare=0
if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage; exit 0; fi
if [[ ${1:-} == --compare ]]; then compare=1; shift; fi
if [[ $# == 0 ]]; then usage >&2; exit 2; fi
out=$1
shift
runner="$(dirname "$0")/../sim/soft16/phaseq_expert.py"
if (( ! compare )); then
    exec python3 "$runner" "$@" --linear-layout fused --out "$out"
fi

mkdir -p "$(dirname "$out")"
mkdir "$out"
for layout in fused separate; do
    python3 "$runner" "$@" --linear-layout "$layout" --out "$out/$layout"
done
for arg in "$@"; do
    if [[ $arg == --prepare-only ]]; then exit 0; fi
done

python3 - "$out" <<'PY'
import csv
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])

def read(layout):
    with (root/layout/'linear.csv').open() as f:
        return {row['profile']: row for row in csv.DictReader(f)}

def manifest_hash(layout):
    return json.loads((root/layout/'workload.json').read_text())['manifest_sha256']

if manifest_hash('fused') != manifest_hash('separate'):
    raise ValueError('Fusion comparison used different capture manifests')
fused, separate = read('fused'), read('separate')
rows = []
for profile, new in fused.items():
    old = separate[profile]
    if old['logical_macs'] != new['logical_macs']:
        raise ValueError(f'{profile}: logical MAC counts disagree')
    old_cycles, new_cycles = int(old['cycles']), int(new['cycles'])
    rows.append(dict(profile=profile, logical_macs=new['logical_macs'], separate_cycles=old_cycles,
                     fused_cycles=new_cycles, saved_cycles=old_cycles-new_cycles,
                     separate_gops=old['gops'], fused_gops=new['gops'], speedup=old_cycles/new_cycles))
with (root/'comparison.csv').open('w', newline='') as f:
    writer = csv.DictWriter(f, fieldnames=rows[0].keys())
    writer.writeheader()
    writer.writerows(rows)
print((root/'comparison.csv').read_text(), end='')
PY
