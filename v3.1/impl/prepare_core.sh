#!/usr/bin/env bash
# Use the exact same local-control variant for simulation and implementation.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1"
cp "$here"/../../v3/rtl/*.sv "$1/"
patch --batch --fuzz=0 -d "$1" -p0 < "$here/local_controls.patch"
