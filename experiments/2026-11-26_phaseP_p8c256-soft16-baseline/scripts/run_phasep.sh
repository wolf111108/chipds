#!/usr/bin/env bash
# Run the committed Phase P zipapp against this checkout.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
exec "${PYTHON:-python3}" "$repo/v2/sim/phasep/phasep_replay.pyz" --repo "$repo" "$@"
