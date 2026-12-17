#!/usr/bin/env bash
# Run this driver detached from the repo root. Never reuse an active directory.
set -eo pipefail
source "$(dirname "$0")/env.sh"
out=${1:-$(mktemp -d "$ROOT/v4.1/build/pi05_mix.XXXXXXXX")}
cd "$out"
pwd
if [[ -e stage.txt ]]; then echo "Output already in use" >&2; exit 1; fi
trap 'echo "failed at $(cat stage.txt)" > exit.txt' ERR
echo preflight > stage.txt
export LC_ALL=C
date > started.txt
hostname >> started.txt
git -C "$ROOT" rev-parse HEAD >> started.txt
printf '%s  %s\n' 70b4c70a99a48a38ebad23ce7dfcd465d62325a1ffccdab2e76772c1c6373614 "$D/routed.dcp" | sha256sum -c -
cmp "$D/prepared_rtl/prepared.sha256" "$ROOT/v4.1/evidence/timing01/prepared.sha256"
(cd "$D/prepared_rtl" && sha256sum --quiet -c prepared.sha256)
sha256sum "$SRC"/*.{py,tcl,sh,svh} "$D/routed.dcp" "$M/user_design/rtl/mig_j1_mig_sim.v" > sources.sha256
python3 "$SRC/vectors.py" > vectors.log
sha256sum */{input.mem,gold.mem,args} > vectors.sha256
if [[ ! -f compiled.sha256 ]]; then
    echo export > stage.txt
    vivado -mode batch -source "$SRC/power.tcl" -tclargs "$D/routed.dcp" export > export.log 2>&1
    echo compiling > stage.txt
    bash "$SRC/compile.sh" > compile.out 2>&1
fi
sha256sum --quiet -c compiled.sha256
echo smoke > stage.txt
python3 -u "$SRC/measure.py" > batch.log 2>&1
echo success > exit.txt
date > mixed_finished.txt
# The gate PHY may fail calibration. Its diagnostic status is independent of the block.
echo running > validation.txt
if python3 -u "$SRC/probe.py" > validation.log 2>&1; then
    echo completed > validation.txt
else
    echo incomplete > validation.txt
fi
date > finished.txt
