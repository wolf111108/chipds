#!/usr/bin/env bash
# Author: wolf111108
# Run independent GEMM checks and collect cycle counts.
# 运行独立矩阵参考模型校验并采集周期计数。
set -euo pipefail
v2_dir=$(cd "$(dirname "$0")/.." && pwd)
exec python3 "$v2_dir/sim/quick/profile.py" "$@"
