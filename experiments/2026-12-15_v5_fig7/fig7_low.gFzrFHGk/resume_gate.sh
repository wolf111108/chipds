#!/usr/bin/env bash
set -eo pipefail
umask 077
echo $$ >gate.pid
echo $$ >"$1"
trap 'rc=$?; echo "$rc" >gate.exit; date >gate.finished; if ((rc)); then echo "failed at $(cat gate.stage)" >>gate.stage; fi' EXIT
date >gate.started
hostname >>gate.started
source src/common.sh
export D=$(cat selected.txt)
grep -qx completed "$D/stage.txt"
(cd "$D"; sha256sum --quiet -c gate.sha256)
(cd ../fig7.sf03ddfL; sha256sum --quiet -c vectors.sha256)
(cd "$OLD"; sha256sum --quiet -c scripts.sha256)
export WORK=$(mktemp -d /dev/shm/v5_gate12.XXXXXXXX)
echo "$WORK" >gate.work
df -h /dev/shm "$OUT" >gate.disk
source <(sed -n '/^compile() (/,/^physical() (/p' src/launch.sh | sed '$d')
echo compile >gate.stage
compile gate 12 >gate12.compile.log 2>&1
echo simulation >gate.stage
python3 -u "$F/measure_fig.py" gate >gate.log 2>&1
echo measured >gate.stage
if grep -qx complete "$OLD/stage.txt"; then
    "$HOME/.conda/envs/chipds/bin/python3" "$F/plot.py" board >board_plot.log 2>&1
    echo complete >gate.stage
fi
