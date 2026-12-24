import os, re, json,csv
from pathlib import Path as P
ref=P(os.environ['REF'])
d=P(os.environ['D'])
src=P('inputs')
s=P('full.v').read_text()
i=s.index('module mig_j1\n')
j=s.index('module mm_tile_ram\n')
assert all(x.startswith('mig_j1') for x in re.findall('^module (\\S+)',s[i:j],re.M))
s=s[:i]+s[j:]
board=(d/'prepared_rtl/v5_vc709.sv').read_text()
ports=board[board.index('    wire [31:0] awaddr;'):board.index('    // Only the descriptor')]
mig=board[board.index('    mig_j1 memory ('):board.index('endmodule')].replace('.sys_rst(sys_rst)', '.sys_rst(sys_rst_IBUF)')
i=s.index('  mig_j1 memory\n')
j=s.index(');',i)+2
assert 'araddr[31:5]' in s[i:j] and 's_axi_awvalid_UNCONNECTED' in s[i:j]
assert re.search(r'issue_valid_reg\s+\(\.C\(ui_clk\)[^;]*\.Q\(issue_valid(?:_reg_0)?\)',s)
assert s.count('.O(pack_data[')==1280
for bit in range(5):assert f'\\state_reg[{bit}] ' in s
s=s[:i]+ports+"""  wire [1:0] rresp;
  assign araddr[4:0]=0;
  assign awaddr=0;
  assign awlen=0;
  assign awvalid=0;
  assign wdata=0;
  assign wvalid=0;
  assign wlast=0;
  assign bready=0;
"""+mig+s[j:]
P('mixed.v').write_text(s)
