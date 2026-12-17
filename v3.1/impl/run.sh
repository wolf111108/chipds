#!/usr/bin/env bash
set -eo pipefail
here=$(cd "$(dirname "$0")" && pwd)
source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh"
mkdir -p "$here/../build"
out=$(mktemp -d "$here/../build/vc709.XXXXXXXX")
cd "$out"
pwd
echo running > stage.txt
trap 'echo failed > stage.txt' ERR
vivado -mode batch -source "$here/build.tcl"
echo completed > stage.txt
