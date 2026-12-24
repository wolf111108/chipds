#!/bin/bash
set -eo pipefail
umask 077
echo $$ >pid.txt
trap 'echo $? >exit_code.txt; date >finished.txt' EXIT
date > started.txt
hostname >> started.txt
source src/common.sh
export D=$OUT/fresh
WORK=$(mktemp -d /dev/shm/v5_snapshot_rzg.XXXXXXXX)
export WORK
echo "$WORK" >work.txt
unset PREV
source src/compile.sh
export TMPDIR=$(mktemp -d /tmp/v5_rzg.XXXXXXXX)
echo "$TMPDIR" >tmpdir.txt
PY="$HOME/.conda/envs/chipds/bin/python3"
df -h "$WORK" /tmp >disk_start.txt
sha256sum -c --quiet inputs.sha256
sha256sum -c --quiet fresh.sha256
sha256sum -c --quiet vectors.sha256
echo running >stage.txt
run_sweep() (
    set -e
    kind=$1
    trap 'echo $? >"$OUT/$kind.exit"' EXIT
    echo compile >"$kind.stage"
    compile "$kind" 12 >"$kind.compile.log" 2>&1
    echo regression >"$kind.stage"
    python3 -u "$F/measure_fig.py" "$kind" >"$kind.log" 2>&1
    echo complete >"$kind.stage"
)
physical() (
    set -e
    trap 'echo $? >"$OUT/physical.exit"' EXIT
    cd "$D"
    echo implementation >"$OUT/route.stage"
    vivado -mode batch -source build.tcl -tclargs ExtraTimingOpt >driver.log 2>&1
    cp summary.csv "$OUT/summary.csv"
    grep -qx completed stage.txt
    echo closed >"$OUT/route.stage"
    echo export >"$OUT/gate.stage"
    vivado -mode batch -source "$OLD/export.tcl" -tclargs "$D/routed.dcp" >export.log 2>&1
    python3 export.py
    sha256sum routed.dcp full.v mixed.v >gate.sha256
    cd "$OUT"
    run_sweep gate
    "$PY" src/plot.py board
    "$PY" src/fig7_pies.py
)
physical >physical.log 2>&1 & r=$!
run_sweep core >core.driver.log 2>&1 & c=$!
run_sweep mig >mig.driver.log 2>&1 & m=$!
status=0
wait "$c" || status=1
wait "$m" || status=1
if ((status==0)); then "$PY" src/plot.py core >core_plot.log 2>&1 || status=1; fi
wait "$r" || status=1
sha256sum -c --quiet inputs.sha256
if ((status)); then echo incomplete >stage.txt; else echo complete >stage.txt; fi
exit "$status"
