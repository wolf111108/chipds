#!/bin/bash
# Source from the selected experiment directory.
export OUT=$PWD
export ROOT=$(realpath "$OUT/../../..")
export OLD=$ROOT/v5/build/pi05_power_b.ttOhteZV
source "$OLD/env.sh"
export D3=$D D=$OUT/baseline
export F=$OUT/src
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
export MPLCONFIGDIR="$OUT/matplotlib"
export PYTHONDONTWRITEBYTECODE=1
export PYTHONPATH="$SRC"
