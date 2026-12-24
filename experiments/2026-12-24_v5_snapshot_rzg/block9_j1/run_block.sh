#!/bin/bash
set -eo pipefail
umask 077
echo $$ >pid.txt
trap 'echo $? >exit_code.txt; date >finished.txt' EXIT
date >started.txt
cd ..
source src/common.sh
export WORK="$(cat work.txt)/block9_j1"
unset PREV
cd block9_j1
mkdir "$WORK"
ln -s "$(dirname "$WORK")/mig12" "$WORK/mig12"
test -x "$WORK/mig12/simv"
python3 -u block.py
