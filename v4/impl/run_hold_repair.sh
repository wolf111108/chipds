#!/usr/bin/env bash
# Run once per mode with Vivado 2018.3 on PATH. Never modify source checkpoints.
set -eu
base=$(realpath "$1")
mode=$2
case "$mode" in
    serial|snapshot_rzg) ;;
    *) echo "Expected serial or snapshot_rzg" >&2; exit 1 ;;
esac
script=$(realpath "$(dirname "$0")/repair_v4_hold.tcl")
echo "$$" > job.pid
date -Is > started_at.txt
hostname > host.txt
trap 's=$?; echo "$s" > exit_code.txt; date -Is > finished_at.txt' EXIT
sha256sum -c inputs.sha256
for method in aggressive buffered; do
    mkdir "$method"
    echo "$method" > stage.txt
    echo "V4_REPAIR $mode $method $(date -Is)"
    rc=0
    (cd "$method" && vivado -mode batch -source "$script" -tclargs "$base/$mode" "$method") || rc=$?
    echo "$rc" > "$method/exit_code.txt"
    if [[ "$rc" == 0 ]] && grep -qx "V4_OOC_PASS $method" "$method/vivado.log" &&
       [[ -s "$method/v4_gemm_core_routed.dcp" ]]; then
        echo "$method" > selected_method.txt
        echo routed_ooc_pass > stage.txt
        exit 0
    fi
    echo "V4_REPAIR did not pass $method (Vivado exit $rc)"
done
echo no_passing_result > stage.txt
exit 2
