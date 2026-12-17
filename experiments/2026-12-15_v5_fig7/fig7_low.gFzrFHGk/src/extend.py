from pathlib import Path as P
p=P('src/tb.sv')
s=p.read_text().replace('IA_WINDOW_BYTES','IA_COST').replace('W_BYTES','W_COST')
s=s.replace('    localparam integer IA_BITS = 8 * P, IA_COST = 16 * P, W_COST = C / 2;', '''    // 0.5 GB/s at 200 MHz adds exactly five half-bytes per cycle.
    // Charge each accepted transfer in those same units.
    localparam integer IA_BITS = 8 * P, IA_COST = 2 * 16 * P, W_COST = C;''')
s=s.replace('gbps = 16','rate2 = 32').replace('"gbps=%d",gbps','"rate2=%d",rate2').replace('service=5*gbps;', '''if(rate2<1 || rate2>64) $fatal(1,"invalid bandwidth");
        service=5*rate2;
        $display("BANDWIDTH half_bytes_per_cycle=%0d",service);''')
s=s.replace('cycle>8000000','cycle>20000000')
p.write_text(s)
p=P('src/measure_fig.py')
s=p.read_text().replace('bw=[2,4,8,12,16,24,32]','bw=[0.5,1,2,4,8,12,16,24,32]')
s=s.replace('opts=dict(path=source,gbps=rate','opts=dict(path=source,rate2=int(2*rate)').replace("f'+gbps={rate}'","f'+rate2={int(2*rate)}'")
s=s[:s.index('        todo=[(d,n,r)')]+'''        todo=[(d,n,r) for r in [1,0.5] for n in [*chains,*(x for x in ops if x not in linked)] for d in stages]
'''+s[s.index("    elif kind=='mig'"):]
s=s.replace("if kind=='core':expected+=3*len(stages)*len(bw)","if kind=='core':expected+=3*len(stages)*2")
s=s.replace("'core':4","'core':6")
p.write_text(s)
p=P('src/plot.py')
s=p.read_text().replace("int(r['gbps'])==rate","float(r['gbps'])==rate").replace("xticks=[0,4,8,12,16,24,32]","xticks=[1,4,8,12,16,24,32]")
s=s.replace('    b.set_ylim(bottom=0);','    b.text(.97,.04,"First points: 0.5, 1, 2 GB/s",transform=b.transAxes,ha="right",fontsize=8)\n    b.set_ylim(bottom=0);')
p.write_text(s)
