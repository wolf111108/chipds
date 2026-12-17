#!/usr/bin/env bash
# Run in a separate output directory, with a Vivado-generated IP directory.
set -eo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
ip=$(realpath "${1:?provide the generated sources_1/ip directory}")
mkdir -p "${2:?provide a simulation output directory}"
cd "$2"
# Keep the generated Verilog declarations only. No Xilinx IP implementation
# is copied to the source tree, and the stubs are never used for synthesis.
sed -n '/^module mig_j1 (/,/^ *);/p' "$ip/mig_j1/mig_j1/user_design/rtl/mig_j1.v" > ports.v
cat "$root/v4.1/sim/mig_model.svh" >> ports.v
echo endmodule >> ports.v
bash "$root/v4.1/impl/prepare_rtl.sh" "$PWD"
vcs -full64 -sverilog -timescale=1ns/1ps -top tb_board -l board_compile.log \
    +define+BG_PE_BEHAVIORAL +define+V2_ACC_SNAPSHOT +define+V2_ROW_ZERO_GATE \
    -f prepared_rtl/files.f ports.v "$root/v3.1/sim/axi_ddr_model.sv" prepared_rtl/v41_vc709.sv "$root/v4.1/sim/tb_board.sv"
./simv -l board.log
grep -q '^V41_BOARD_PASS' board.log
