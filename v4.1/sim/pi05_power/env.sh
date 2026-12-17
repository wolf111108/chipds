# Source from an isolated output directory.
source /usr/share/Modules/init/bash
module use /NAS/cad/modules
module load synopsys/vcs/P-2019.06-SP2-9
source "$HOME/tools/Xilinx/Vivado/2018.3/settings64.sh"
export SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export ROOT=$(cd "$SRC/../../.." && pwd)
export D=$ROOT/v4.1/build/vc709.5tGyMBAK
export M=$D/project/v41.srcs/sources_1/ip/mig_j1/mig_j1
export X=$XILINX_VIVADO/data/verilog/src
export PYTHONDONTWRITEBYTECODE=1
