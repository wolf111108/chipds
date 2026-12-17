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
assert re.search(r'issue_valid_reg\s+\(\.C\(ui_clk\)[^;]*\.Q\(issue_valid_reg_0\)',s)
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
tb=(ref/'io_tb.sv').read_text().replace('v41_vc709 dut','v5_vc709 dut')
head=tb[:tb.index('integer wb,')]
head+=tb[tb.index('task automatic send_byte'):tb.index('always @(posedge ck) if(counting)')]
head+='wire [4:0] sched={'+','.join(f'dut.system_i.\\state_reg[{b}] .Q' for b in range(4,-1,-1))+'};\n'
head+=(P('scripts')/'monitor5.svh').read_text().replace('// DDR_WRITE', '\n'.join(f'{i}: mem_rnk[0].gen_mem[{i}].u_comp_ddr3.memory_write(addr[31:29],addr[28:13],addr[12:3],lane);' for i in range(8)))
P('io_tb.sv').write_text(head+tb[tb.index('integer nref='):])
jobs={}
files=[open(src/(f+'.mem')) for f in ['weight','ia','hints','pack']]
for l,r in zip((src/'jobs.txt').read_text().splitlines(),csv.DictReader(open(src/'ref.csv')),strict=True):
 mode,m,length,wb,ab,first,pb=map(int,l.split())
 n=r['op'].replace('+','_')
 a=0x700000
 w=0x400000 if n in ['K','Up'] else 0x100000
 hint=w^0x500000 if n in ['Q','K','Gate'] else 0
 hit=int(n in ['K','V','Up'])
 desc=w|(a<<32)|(hint<<64)|((mode&7)<<96)|(m<<99)|(length<<102)|(1<<113)|(6<<114)|(6<<119)|(6<<124)|((mode>>3)<<129)|(bool(hint)<<130)
 ab=ab*5//2
 hb=2048 if hint else 0
 counts=[wb,ab,hb,pb]
 data=[''.join(next(f) for _ in range(c)) for c,f in zip(counts,files)]
 op=P(n);op.mkdir(exist_ok=True)
 (op/'input.mem').write_text(''.join(data[:3]))
 (op/'gold.mem').write_text(data[3])
 jobs[n]=dict(desc=f'{desc:040x}',wb=wb,ab=ab,hb=hb,hit=hit,pb=pb,issues=int(r['issued']),expected=int(r['weight_kv_bytes'])//64+ab,slabs=40 if mode==9 else 1)
 assert jobs[n]['expected']==wb+hb+ab-2048*hit
for f in files:assert not f.read()
for n,nextop in [('Q','K'),('K','V'),('Gate','Up')]:
 assert (P(n)/'input.mem').read_text().splitlines()[-2048:]==(P(nextop)/'input.mem').read_text().splitlines()[:2048]
assert len(jobs)==9
P('jobs.json').write_text(json.dumps(jobs,indent=2))
