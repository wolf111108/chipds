#!/usr/bin/env bash
set -eo pipefail
here=$(cd "$(dirname "$0")" && pwd)
source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh"
mkdir -p "$here/../build"
out=$(mktemp -d "$here/../build/vc709.XXXXXXXX")
cd "$out"
pwd
echo starting > stage.txt
trap 'echo "failure at $(cat stage.txt)" >&2; echo failed > exit.txt' ERR
vivado -mode batch -source "$here/build.tcl"
test "$(cat stage.txt)" = completed
echo success > exit.txt
