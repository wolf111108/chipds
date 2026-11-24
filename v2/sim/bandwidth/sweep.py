"""Sweep the shared-read service rate on a completed Phase P streaming replay."""
import argparse
import csv
import json
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
CLOCK_PERIOD_NS = 5
RATES = (2, 4, 8, 16, 32, 64, 128)


def prepare(replay, out):
    summary = json.loads((replay / 'summary.json').read_text())
    if (summary['status'] != 'PASS' or summary['schedule'] != 'streaming' or
            (summary['p'], summary['c'], summary['lanes']) != (8, 256, 32)):
        raise ValueError('A completed P8/C256/L32 streaming replay is required')
    count = summary['output_tiles']
    k = summary['shape_M_K_N'][1]
    seen, image = {}, []
    with (out/'desc.txt').open('w') as desc:
        bases = [[], []]
        for j, filename in enumerate(('act.mem','weight.mem')):
            with (replay/'sim'/filename).open() as f:
                for _ in range(count):
                    rows = tuple(int(f.readline(), 16) for _ in range(k))
                    key = (j, rows)
                    if key not in seen:
                        while len(image)%8:
                            image.append(0)
                        seen[key] = len(image)
                        for row in rows:
                            for w in range(8 if j else 1):
                                image.append((row >> (128*w)) & ((1<<128)-1))
                    bases[j].append(seen[key])
                if f.read().strip():
                    raise ValueError('surplus operand data')
        for a,w in zip(*bases):
            print(a,w,file=desc)
    if len(image)>183552:
        raise ValueError('Preloaded image exceeds the actual shared BRAM')
    (out/'image.mem').write_text(''.join(f'{v:032x}\n' for v in image))
    return summary,k,len(image)


def plot(rows, out):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    for field,label in [('latency_ms','Latency (ms)'),('pe_util_pct','PE issue utilization (%)'),
                        ('throughput_gmac_s','Effective throughput (GMAC/s)'),
                        ('core_dynamic_w','Core dynamic power (W)')]:
        if any(field not in row for row in rows):
            continue
        fig,ax=plt.subplots(figsize=(5,3.1))
        for mode,color,marker in [('dense','#C8787B','o'),('skip','#31859B','s')]:
            subset=[r for r in rows if r['mode']==mode]
            ax.plot([r['gbps'] for r in subset],[r[field] for r in subset],
                    color=color,marker=marker,label=mode)
        ax.set_xscale('log',base=2)
        ax.set_xticks(RATES,labels=RATES)
        ax.set(xlabel='Shared read bandwidth limit (GB/s)',ylabel=label)
        ax.legend(frameon=False)
        fig.tight_layout()
        fig.savefig(out/(field+'.svg'))
        plt.close(fig)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('replay',type=Path)
    parser.add_argument('out',type=Path)
    parser.add_argument('--sim',choices=('vcs','iverilog'),default='vcs')
    parser.add_argument('--core-dcp',type=Path,help='Core-only P8/C256/K768 row32 routed checkpoint')
    args=parser.parse_args()
    out=args.out.resolve()
    out.mkdir(parents=True,exist_ok=False)
    replay=args.replay.resolve()
    summary,k,words=prepare(replay,out)
    effective_macs = k * summary["unique_outputs_checked_per_mode"]
    rows=[]
    def run(cmd,cwd):
        subprocess.run(list(map(str,cmd)),cwd=cwd,check=True)
    if args.core_dcp:
        run(['vivado','-mode','batch','-source',HERE/'power.tcl','-tclargs','export',
             args.core_dcp.resolve(),out],out)
    for rate in RATES:
        area=out/str(rate)
        area.mkdir()
        exe=area/'simv'
        defines=[f'RATE={CLOCK_PERIOD_NS*rate}',f'BW_K={k}','BG_PE_BEHAVIORAL']
        if args.sim=='vcs':
            cmd=['vcs','-full64','-sverilog','-top','tb_bw','-Mdir='+str(area/'csrc'),
                 '-pvalue+tb_bw.K='+str(k),*['+define+'+d for d in defines]]
        else:
            cmd=['iverilog','-g2012','-s','tb_bw','-Ptb_bw.K='+str(k),*['-D'+d for d in defines]]
        run([*cmd,'-o',exe,'-f','v2/rtl/files.f',HERE/'tb_bw.sv'],ROOT)
        for mode in ('dense','skip'):
            dst=area/mode
            dst.mkdir()
            for name in ('desc.txt','image.mem'):
                (dst/name).symlink_to(out/name)
            (dst/'golden.mem').symlink_to(replay/'sim'/mode/'rtl_outputs.mem')
            plus=[f'+tiles={summary["output_tiles"]}',f'+words={words}',f'+skip={int(mode=="skip")}',
                  f'+issues={summary["totals"][mode]["issued_groups"]}']
            run(([exe] if args.sim=='vcs' else ['vvp',exe])+plus,dst)
            start,end,issues=map(int,(dst/'metrics.txt').read_text().split())
            cycles=end-start
            elapsed_ns = cycles * CLOCK_PERIOD_NS
            row=dict(gbps=rate,mode=mode,cycles=cycles,latency_ms=elapsed_ns/1e6,
                     effective_macs=effective_macs,throughput_gmac_s=effective_macs/elapsed_ns,
                     issues=issues,pe_util_pct=100*issues/cycles)
            if args.core_dcp:
                run(['bash',HERE/'power.sh',args.core_dcp.resolve(),out,k,rate,start,end,*plus],dst)
                row['core_dynamic_w']=float((dst/'dynamic_w.txt').read_text())
            rows.append(row)
    for row in rows:
        dense=next(r for r in rows if r['gbps']==row['gbps'] and r['mode']=='dense')
        row['speedup_vs_dense']=dense['cycles']/row['cycles']
    with (out/'sweep.csv').open('w') as f:
        writer=csv.DictWriter(f,fieldnames=rows[0])
        writer.writeheader()
        writer.writerows(rows)
    plot(rows,out)


if __name__=='__main__':
    main()
