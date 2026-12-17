out=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$out/../../.." && pwd)
source "$root/v4.1/sim/pi05_power/env.sh"
export D=$root/v5/build/close.ExtraTimingOpt.vQMFUzVJ
export SRC=$out/scripts
export REF=$root/v4.1/build/pi05_block_fast.Td3mohHC
export base=$root/v4.1/build/pi05_wlast.ACafPI8d
export gate=$root/v4.1/build/pi05_ddr_io.NptUHKKR/inputs/FAST/mig_for_v41.v
export DATA=$out/inputs
export LC_ALL=C
export PYTHONPATH=$SRC
