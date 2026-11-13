#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
selection=${1:-compare}
period=${2:-5.0}
stage=${3:-route}
part=${4:-xc7vx690tffg1761-2}
generated="$here/out/generated"
python3 "$here/generate.py"
# Run once before a measurement campaign, not before each individual top:
# python3 "$here/verify.py" --select all
out="$here/out/${part}_${period}ns_${stage}/$selection"
mkdir -p "$out"
vivado -mode batch -source "$here/run_dse.tcl" \
    -tclargs "$generated" "$selection" "$period" "$stage" "$part" 2>&1 | tee "$out/vivado.log"
args=("$out/manifest.json" --summary "$out/summary.csv" --stage "$stage" --out "$out/tables" --cases-file "$out/selected_cases.txt")
if [[ "$stage" == route ]] && python3 - "$out/summary.csv" <<'PY'
import csv, sys
with open(sys.argv[1]) as f:
    sys.exit(0 if any(r['stage']=='route' for r in csv.DictReader(f)) else 1)
PY
then
    vivado -mode batch -source "$here/../dsp_packing/run_power.tcl" \
        -tclargs "$out" 2>&1 | tee "$out/vivado_power.log"
    args+=(--power "$out/power_summary.csv")
fi
python3 "$here/report.py" "${args[@]}"
if [[ $(wc -l < "$out/failures.csv") -gt 1 ]]; then
    echo "Some candidates failed; see $out/failures.csv. Successful results are retained." >&2
    exit 1
fi
