#!/usr/bin/env bash
set -euo pipefail
repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
for required_tool in python3 iverilog vvp; do
    command -v "$required_tool" >/dev/null || { echo "Missing dependency: $required_tool" >&2; exit 1; }
done
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/chipds-dsp-test.XXXXXX")"
trap 'rm -rf -- "$build_dir"' EXIT
sources=(
    "$repo_dir/rtl/dsp/dsp48e1_mul_model.sv"
    "$repo_dir/rtl/dsp/dsp48e1_mul.sv"
    "$repo_dir/rtl/dsp/bg_dsp_pack_2x2.sv"
    "$repo_dir/rtl/dsp/bg_dsp_mac_2x2.sv"
    "$repo_dir/tests/dsp/tb_dsp_packing.sv"
)
python3 "$repo_dir/tests/dsp/check_packing_math.py"
iverilog -g2012 -Wall -s tb_dsp_packing -o "$build_dir/model.vvp" "${sources[@]}"
vvp "$build_dir/model.vvp"

# Optional independent validation against AMD/Xilinx's functional library.
# Point to a directory containing the unmodified DSP48E1.v and glbl.v.
if [[ -n "${UNISIM_DIR:-}" ]]; then
    test -f "$UNISIM_DIR/DSP48E1.v"
    test -f "$UNISIM_DIR/glbl.v"
    iverilog -g2012 -s tb_dsp_packing -s glbl \
        -Ptb_dsp_packing.USE_DSP48E1=1 \
        -o "$build_dir/unisim.vvp" "${sources[@]}" \
        "$UNISIM_DIR/DSP48E1.v" "$UNISIM_DIR/glbl.v"
    vvp "$build_dir/unisim.vvp"
fi
