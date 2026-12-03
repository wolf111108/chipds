#!/usr/bin/env bash
set -euo pipefail
exec "${PYTHON:-python3}" "$(dirname "$0")/../sim/soft16/expert_10x256.py" "$@"
