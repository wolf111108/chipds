#!/usr/bin/env bash
# Author: wolf111108
# EN: Serially run 10x256 VCS RTL replay and post-route 200 MHz SAIF power on
#     captured pi05 samples (Round 1: INT8 KV; Round 2: Scheme A INT4 KV).
# 中文：串行执行真实采样 pi05 的两轮 10x256 VCS 实测与门级能耗仿真（INT8 KV -> INT4 KV），临时文件自动清理。
set -euo pipefail

SAMPLES=${1:-pi05_phaseq_gemm_samples.zip}
OUT=${2:-outputs/2026-12-04_pi05_captured-kv8-kv4-power-edap/suite}

if [[ ! -e "$SAMPLES" ]]; then
    echo "ERROR: sample path not found: $SAMPLES" >&2
    exit 2
fi
if [[ -f "$SAMPLES" ]]; then
    if ! unzip -tq "$SAMPLES" "candidates/expert/*" >/dev/null 2>&1 && \
       ! unzip -tq "$SAMPLES" "manifest.json" >/dev/null 2>&1; then
        echo "ERROR: ZIP archive is incomplete or corrupted (missing candidates/expert/*): $SAMPLES" >&2
        exit 2
    fi
fi

if ! command -v vcs >/dev/null 2>&1; then
    if [[ -d /NAS/cad ]] && [[ -f /usr/share/Modules/init/bash ]]; then
        source /usr/share/Modules/init/bash
        module load synopsys/vcs/P-2019.06-SP2-9 < /dev/null
    else
        echo "ERROR: vcs is not accessible in current environment" >&2
        exit 127
    fi
fi
if [[ -z "${XILINX_VIVADO:-}" ]]; then
    if [[ -f "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh" ]]; then
        source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh" < /dev/null
    else
        echo "ERROR: XILINX_VIVADO is not accessible in current environment" >&2
        exit 127
    fi
fi

SHM_BASE=/dev/shm
if [[ ! -d "$SHM_BASE" ]]; then SHM_BASE=/tmp; fi
RUN_TMP=$(mktemp -d "$SHM_BASE/chipds_suite_tmp.XXXXXX")
cleanup() {
    rm -rf "$RUN_TMP"
}
trap cleanup EXIT INT TERM
export TMPDIR="$RUN_TMP"

shift $(( $# >= 2 ? 2 : $# ))
"${PYTHON:-python3}" "$(dirname "$0")/pi05_captured.py" \
    --samples "$SAMPLES" --out "$OUT" "$@"
