#!/usr/bin/env bash
# Apply V5 changes only to private V4.1 prepared sources, never to older RTL.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
v5=$(dirname "$here")
out=${1:?build directory}/prepared_rtl
bash "$v5/../v4.1/impl/prepare_rtl.sh" "$1"
cd "$out"
patch --batch --forward --fuzz=0 -p0 < "$v5/rtl/resident.patch"
patch --batch --forward --fuzz=0 -p0 < "$v5/rtl/timing.patch"
cp "$v5"/rtl/*.sv .
cp "$here/v5_vc709.sv" .
sed -i -e '/\/v31_write.sv$/d' -e '/\/v41_system.sv$/d' -e '/\/v4_weight_ram.sv$/d' files.f
for f in v5_*.sv; do
    if [[ "$f" != v5_vc709.sv ]]; then echo "$PWD/$f" >> files.f; fi
done
sha256sum *.sv *.v > prepared.sha256
