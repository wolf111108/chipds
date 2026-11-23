#!/usr/bin/env bash
# File: run_uvm.sh
# Author: wolf111108
# EN: Build the matrix UVM test once and run every requested seed.
# 中文：编译一次矩阵核心 UVM 测试，然后依次运行指定的随机种子。
set -euo pipefail

v2_dir=$(cd "$(dirname "$0")/.." && pwd)
simulator=${SIM:-vcs}
out=${BUILD_DIR:-"$v2_dir/build/uvm/$simulator"}
mkdir -p "$out"
out=$(cd "$out" && pwd)
if (( $# == 0 )); then set -- 101 202 303; fi
for seed in "$@"; do
    [[ $seed =~ ^[0-9]+$ ]] || { echo "Expected integer seed, got $seed" >&2; exit 2; }
done

rtl_sources=()
while IFS= read -r source || [[ -n $source ]]; do
    [[ -z $source || $source == \#* ]] && continue
    rtl_sources+=("$v2_dir/../$source")
done < "$v2_dir/rtl/files.f"
test_args=(+define+BG_PE_BEHAVIORAL "+incdir+$v2_dir/rtl" "+incdir+$v2_dir/sim/uvm"
           "+define+TEST_P=${P:-4}" "+define+TEST_C=${C:-7}" "+define+TEST_K=${K:-17}"
           "${rtl_sources[@]}" "$v2_dir/sim/uvm/tb_matrix_core.sv")

case "$simulator" in
    vcs)
        compiler=${VCS:-vcs}
        command -v "$compiler" >/dev/null || { echo "VCS compiler missing: $compiler" >&2; exit 2; }
        cd "$out"
        "$compiler" -full64 -sverilog -timescale=1ns/1ps -ntb_opts uvm-1.2 \
            "${test_args[@]}" -top tb_matrix_core -Mdir="$out/csrc" -o "$out/simv" -l compile.log
        binary="$out/simv"
        seed_arg=+ntb_random_seed=
        ;;
    verilator)
        compiler=${VERILATOR:-verilator}
        command -v "$compiler" >/dev/null || { echo "Verilator compiler missing: $compiler" >&2; exit 2; }
        uvm_src=$(cd "${UVM_HOME:?Set UVM_HOME to the Accellera IEEE 2020.3.1 tree}/src" && pwd)
        cd "$out"
        "$compiler" --binary --timing --assert --top-module tb_matrix_core \
            --Mdir "$out/obj_dir" --timescale 1ns/1ps -Wno-fatal -j "${JOBS:-2}" \
            --output-groups 10 "-I$uvm_src" +define+UVM_NO_DPI "$uvm_src/uvm_pkg.sv" \
            "${test_args[@]}" 2>&1 | tee compile.log
        binary="$out/obj_dir/Vtb_matrix_core"
        seed_arg=+verilator+seed+
        ;;
    *) echo "SIM must be vcs or verilator" >&2; exit 2 ;;
esac
for seed in "$@"; do
    log="$out/seed_${seed}.log"
    "$binary" "${seed_arg}$seed" "+PAIRS=${PAIRS:-6}" 2>&1 | tee "$log"
    # A simulator may return success even when the report server saw errors.
    grep -Eq '\[MATRIX_UVM_PASS\]' "$log"
    grep -Eq '^[[:space:]]*UVM_ERROR[[:space:]]*:[[:space:]]*0[[:space:]]*$' "$log"
    grep -Eq '^[[:space:]]*UVM_FATAL[[:space:]]*:[[:space:]]*0[[:space:]]*$' "$log"
done
