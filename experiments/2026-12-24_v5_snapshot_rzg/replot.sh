#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
sha256sum --quiet -c SHA256SUMS
tmp=$(mktemp -d)
printf 'Plot directory: %s/run/figures\n' "$tmp"
cp -R . "$tmp/run"
ln -s "$(realpath ../2026-12-15_v5_fig7/pi05_power_b.ttOhteZV)" "$tmp/pi05_power_b.ttOhteZV"
cd "$tmp/run"
export OLD="$tmp/pi05_power_b.ttOhteZV" WORK="$PWD" MPLCONFIGDIR="$tmp/mpl"
python3 src/plot.py core
python3 src/plot.py board
python3 src/fig7_pies.py
grep -E '\.(png|csv)$' SHA256SUMS | sha256sum --quiet -c -
