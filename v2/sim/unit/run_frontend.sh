#!/usr/bin/env bash
# =====================================================================
# File / 文件: run_frontend.sh | Author: wolf111108
# EN: Reproduce the local sparse-frontend unit regression with Icarus.
# CN: 使用 Icarus 验证单行、非二次幂和二次幂深度的乒乓前端。
# =====================================================================
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for dims in '3 5 33' '8 16 1' '2 1 16' '4 7 65'; do
    read -r tokens channels depth <<< "$dims"
    iverilog -g2012 -s tb_mm_tile_frontend \
        -Ptb_mm_tile_frontend.P="$tokens" -Ptb_mm_tile_frontend.C="$channels" \
        -Ptb_mm_tile_frontend.K_MAX="$depth" -o "$work/test.vvp" \
        "$root/v2/rtl/mm_tile_ram.sv" "$root/v2/rtl/mm_tile_frontend.sv" \
        "$root/v2/sim/unit/tb_mm_tile_frontend.sv"
    vvp "$work/test.vvp"
done
