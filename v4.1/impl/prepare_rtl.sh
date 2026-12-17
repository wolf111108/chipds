#!/usr/bin/env bash
# Isolate the board-specific physical changes from the standalone V4 sources.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
out=$(realpath -m "${1:?provide a work directory}/prepared_rtl")
mkdir -p "$out"
cd "$out"
: > files.f
for manifest in "$root/v4/rtl/files.f" "$root/v4.1/rtl/files.f"; do
    while IFS= read -r path || [[ -n $path ]]; do
        [[ -n $path ]] || continue
        cp "$root/$path" .
        printf '%s\n' "$out/${path##*/}" >> files.f
    done < "$manifest"
done
cp "$here/v41_vc709.sv" .
patch --batch --forward --fuzz=0 -p0 < "$here/local_controls.patch"
sha256sum *.sv *.v > prepared.sha256
