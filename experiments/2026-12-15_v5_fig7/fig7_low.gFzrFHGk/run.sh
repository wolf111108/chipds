#!/bin/bash
set -eo pipefail
umask 077
echo $$ >pid.txt
echo $$ >"$1"
trap 'rc=$?; echo "$rc" >exit_code.txt; date >finished.txt' EXIT
date > started.txt
hostname >> started.txt
source src/common.sh
export BASE=$ROOT/v5/build/fig7.sf03ddfL/baseline
export CHAIN=$ROOT/v5/build/fig7_chain.ykWwmLTo
export D=$BASE
export WORK=$(mktemp -d /dev/shm/v5_low.XXXXXXXX)
echo "$WORK" >work.txt
df -h /dev/shm "$OUT" >disk_start.txt
sha256sum --quiet -c fresh.sha256
(cd "$BASE/.."; sha256sum -c --quiet rtl.sha256; sha256sum -c --quiet vectors.sha256)
sha256sum "$BASE/routed.dcp" "$CHAIN/core_block.csv" "$CHAIN/handoff.csv" src/*.{py,sv,sh} incremental/opt.tcl fresh/build.tcl run.sh >inputs.sha256
source <(sed -n '/^compile() (/,/^physical() (/p' src/launch.sh | sed '$d')
low() (
    set -e
    trap 'echo $? > "$OUT/low.exit"' EXIT
    echo low_rates >low.stage
    sweep core
    echo validation >low.stage
    "$HOME/.conda/envs/chipds/bin/python3" "$F/nine.py" merge
    echo nine_rates_complete >low.stage
    if [[ ! -s "$CHAIN/mig_sparsity.csv" ]] && [[ -r "$CHAIN/pid.txt" ]]; then
        # One blocking wait for the original MIG job. No polling loop.
        python3 - "$CHAIN" <<'PY'
import os,sys,select
from pathlib import Path
p=Path(sys.argv[1])
pid=int((p/'pid.txt').read_text())
try:
    fd=os.pidfd_open(pid)
    if b'resume.sh' in Path(f'/proc/{pid}/cmdline').read_bytes():
        ev=select.poll()
        ev.register(fd,select.POLLIN)
        ev.poll()
except (ProcessLookupError,FileNotFoundError,AttributeError,OSError):
    pass
PY
    fi
    if [[ -s "$CHAIN/mig_sparsity.csv" ]]; then
        "$HOME/.conda/envs/chipds/bin/python3" "$F/nine.py" plot
        echo combined_plot_complete >low.stage
    fi
)
physical() (
    set -e
    trap 'echo $? > "$OUT/physical.exit"' EXIT
    cd "$OUT/incremental"
    echo incremental >"$OUT/route.stage"
    if vivado -mode batch -source opt.tcl >driver.log 2>&1 && grep -qx completed stage.txt; then
        export D=$PWD
    else
        cd "$OUT/fresh"
        echo fresh >"$OUT/route.stage"
        vivado -mode batch -source build.tcl -tclargs ExtraTimingOpt >driver.log 2>&1
        grep -qx completed stage.txt
        export D=$PWD
    fi
    echo "$D" >"$OUT/selected.txt"
    cp summary.csv "$OUT/summary.csv"
    echo closed >"$OUT/route.stage"
    echo export >"$OUT/gate.stage"
    vivado -mode batch -source "$OLD/export.tcl" -tclargs "$D/routed.dcp" >export.log 2>&1
    python3 export.py
    sha256sum routed.dcp full.v mixed.v >gate.sha256
    cd "$OUT"
    echo compile >gate.stage
    compile gate 12 >gate12.compile.log 2>&1
    echo simulation >gate.stage
    python3 -u "$F/measure_fig.py" gate >gate.log 2>&1
    echo measured >gate.stage
    if grep -qx complete "$OLD/stage.txt"; then
        "$HOME/.conda/envs/chipds/bin/python3" "$F/plot.py" board >board_plot.log 2>&1
        echo complete >gate.stage
    fi
)
physical >physical.log 2>&1 & r=$!
low >low.log 2>&1 & b=$!
status=0
wait "$b" || status=1
wait "$r" || status=1
sha256sum -c --quiet inputs.sha256
exit "$status"
