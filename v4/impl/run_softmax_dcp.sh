#!/usr/bin/env bash
# Run from a fresh directory, with Vivado 2018.3 on PATH.
set -eu
root=$PWD
input=$(realpath "$1")
script=$(realpath "$(dirname "$0")/optimize_softmax_dcp.tcl")
echo "$$" > job.pid
date -Is > started_at.txt
hostname > host.txt
trap 's=$?; echo "$s" > exit_code.txt; date -Is > finished_at.txt' EXIT
sha256sum "$input" > input.sha256
printf 'method,stage,wns_ns,tns_ns,setup_failing,whs_ns,ths_ns,hold_failing,wpws_ns,pulse_failing,routable,fully_routed,route_errors,drain_buffers\n' > results.csv

run_stage() {
    local name=$1 dcp=$2 action=$3 rc=0
    mkdir "$name" || return 1
    echo "$name" > stage.txt
    echo "V4_START $name $(date -Is)"
    (cd "$name" && vivado -mode batch -source "$script" -tclargs "$dcp" "$action") || rc=$?
    echo "$rc" > "$name/exit_code.txt"
    if [[ -f "$name/summary.csv" ]]; then
        awk -v mode="$name" 'NR>1 {print mode "," $0}' "$name/summary.csv" >> results.csv
    fi
    [[ "$rc" == 0 ]] && grep -Fxq "V4_OOC_PASS $action" "$name/vivado.log"
}

# Stop at the first verified solution. Never chain changes from failed trials.
for method in critical last_branch middle_branch first_branch move explore; do
    if ! run_stage "$method" "$input" "$method"; then continue; fi
    candidate="$root/$method/v4_gemm_core_routed.dcp"
    if [[ -s "$candidate" ]] && run_stage "${method}_verify" "$candidate" verify; then
        sha256sum -c input.sha256
        sha256sum "$candidate" > selected.sha256
        echo "$method" > selected_method.txt
        echo verified_ooc_pass > stage.txt
        echo "V4_VERIFIED $candidate"
        exit 0
    fi
done
echo no_verified_result > stage.txt
exit 2
