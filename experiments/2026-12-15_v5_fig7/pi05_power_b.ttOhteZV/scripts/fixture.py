"""Use the passive file monitor with a named pipe. Keep all DUT and DDR behavior intact."""
from pathlib import Path
import sys
from prepare_block import build, once
fast,base=map(Path,sys.argv[1:])
build(fast,base)
p=Path('io_tb.sv')
s=once(p.read_text(),'io_flush("job.counts");','io_sample("D");')
s=once(s,'                io_begin();\n                $toggle_start();','                $toggle_start();')
s=once(s,'                io_flush("tail.counts");','')
s=once(s,'            $display("DDR_TAIL','            io_end();\n            $display("DDR_TAIL')
p.write_text(s)
# Absolute scratch path provided to the monitor. Keep the simulator cwd on local tmpfs.
