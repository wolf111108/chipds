#!/usr/bin/env bash
# Route the standalone soft16 core and collect evidence even when STA fails.
set -euo pipefail
scripts=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$scripts/../.." && pwd)
profile=--soft16-core
retry=0
period_ns=5.000
usage() { echo "Usage: bash $0 [--window-snapshot | --window-serial] [--300mhz] [--postroute-opt] [new_run_directory]"; }
while [[ ${1:-} == --* ]]; do
    case $1 in
        --window-serial|--window-snapshot)
            if [[ $profile != --soft16-core ]]; then usage >&2; exit 2; fi
            profile=$1 ;;
        --300mhz) period_ns=3.333 ;;
        --postroute-opt) retry=1 ;;
        --help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done
if (( $# > 1 )); then usage >&2; exit 2; fi
if (( $# )); then
    mkdir -p "$(dirname "$1")"
    mkdir -- "$1"
    out=$(cd "$1" && pwd)
else
    mkdir -p "$root/build"
    out=$(mktemp -d "$root/build/${profile#--}-l64-${period_ns}ns-XXXXXXXX")
fi
echo "Run directory: $out"
echo "Core clock period: $period_ns ns"
if git -C "$root" rev-parse HEAD > "$out/source_revision.txt"; then
    git -C "$root" status --short -- v2/rtl v2/impl v2/scripts >> "$out/source_revision.txt"
fi
rc=0
bash "$scripts/run_route.sh" "$profile" "$out" 8 256 768 "$period_ns" || rc=$?
route_rc=$rc
stage=$(cat "$out/stage.txt" 2>/dev/null || true)
if (( retry && route_rc != 0 )) && [[ $stage == routed_timing_failed && -s $out/v2_gemm_core_routed.dcp ]]; then
    echo "Retrying physical optimization from the routed checkpoint."
    rc=0
    (cd "$out" && "${VIVADO:-vivado}" -mode batch -log postroute_vivado.log -journal postroute_vivado.jou \
        -source "$root/v2/impl/repair_core_hold.tcl" \
        -tclargs v2_gemm_core_routed.dcp postroute ExploreWithHoldFix "$period_ns") || rc=$?
fi
(
    cd "$out"
    shopt -s nullglob
    {
        echo "vivado_exit=$route_rc"
        echo "profile=$profile final_exit=$rc"
        echo "target_period_ns=$period_ns"
        if [[ -f stage.txt ]]; then cat stage.txt; fi
        if [[ -f summary.csv ]]; then cat summary.csv; fi
        if [[ -f postroute/summary.csv ]]; then cat postroute/summary.csv; fi
        for report in routed_{setup,hold}_{internal,input,output}.rpt; do
            [[ -f $report ]] || continue
            echo "$report"
            awk '/^Slack \(/ {if (seen++) exit; print} seen && /^[[:space:]]*(Source:|Destination:|Path Type:|Data Path Delay:)/ {print}' "$report"
        done
    } | tee timing_overview.txt
    files=(source_revision.txt timing_overview.txt *.rpt *.tsv *.csv *.xdc postroute/*.rpt postroute/*.tsv postroute/*.csv postroute/*.txt)
    for f in config.txt stage.txt snapshot_bank.txt vivado.log postroute_vivado.log; do
        if [[ -f $f ]]; then files+=("$f"); fi
    done
    tar -czf timing_evidence.tar.gz -- "${files[@]}"
)
echo "Timing reports: $out/timing_evidence.tar.gz"
exit "$rc"
