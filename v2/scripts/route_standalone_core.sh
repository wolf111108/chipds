#!/usr/bin/env bash
# Route the standalone soft16 core and collect evidence even when STA fails.
set -euo pipefail
scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$scripts/../.." && pwd)
if (( $# > 1 )); then echo "Usage: bash $0 [new_run_directory]" >&2; exit 2; fi
if (( $# )); then
    mkdir -p "$(dirname "$1")"
    mkdir -- "$1"
    out=$(cd "$1" && pwd)
else
    mkdir -p "$root/build"
    out=$(mktemp -d "$root/build/soft16-core-l64-XXXXXXXX")
fi
echo "Run directory: $out"
if git -C "$root" rev-parse HEAD > "$out/source_revision.txt"; then
    git -C "$root" status --short -- v2/rtl v2/impl v2/scripts >> "$out/source_revision.txt"
fi
rc=0
bash "$scripts/run_route.sh" --soft16-core "$out" 8 256 768 5.000 || rc=$?
(
    cd "$out"
    shopt -s nullglob
    {
        echo "vivado_exit=$rc"
        if [[ -f stage.txt ]]; then cat stage.txt; fi
        if [[ -f summary.csv ]]; then cat summary.csv; fi
        for report in routed_{setup,hold}_{internal,input,output}.rpt; do
            [[ -f $report ]] || continue
            echo "$report"
            awk '/^Slack \(/ {if (seen++) exit; print} seen && /^[[:space:]]*(Source:|Destination:|Path Type:|Data Path Delay:)/ {print}' "$report"
        done
    } | tee timing_overview.txt
    files=(source_revision.txt timing_overview.txt *.rpt *.tsv *.csv *.xdc)
    for f in config.txt stage.txt vivado.log; do
        if [[ -f $f ]]; then files+=("$f"); fi
    done
    tar -czf timing_evidence.tar.gz -- "${files[@]}"
)
echo "Timing reports: $out/timing_evidence.tar.gz"
exit "$rc"
