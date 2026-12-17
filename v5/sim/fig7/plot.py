"""Generate Fig. 7 from verified rows only. Never impute unmeasured energy."""
import csv,json,os,sys
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
from matplotlib.ticker import PercentFormatter
import numpy as np
from measure_fig import save,ops,stages,bw,sparse,old,out,require,tasks
colors=['#475666','#C45449','#176D8A']
marks=['s','^','o']
mac=1073561600
plt.rcParams.update({'font.family':'DejaVu Sans','svg.fonttype':'none','pdf.fonttype':42,
 'axes.spines.top':False,'axes.spines.right':False,'axes.edgecolor':'#425362','axes.labelweight':'bold',
 'axes.titleweight':'bold','axes.titlepad':14,'text.color':'#1C2934','font.size':9})
def rows(kind,label,names,rates,designs):
    data=list(csv.DictReader(open(f'{kind}_{label}.csv')))
    keyed={(r['design'],r['op'],r['gbps']):r for r in data}
    require(len(data)==len(keyed) and set(keyed)=={(d,n,str(b)) for d in designs for n in names for b in rates},label)
    return keyed
def finish(fig,name):
    folder=out/'figures'
    folder.mkdir(exist_ok=True)
    for ext in ['png','pdf','svg']:
        fig.savefig(folder/(name+'.'+ext),dpi=300,bbox_inches='tight',pad_inches=.12)
    plt.close(fig)
def evaluation():
    data=list(csv.DictReader(open('core_sparsity.csv')))
    mig=rows('mig','sparsity',sparse,['J1'],stages)
    data+=list(mig.values())
    by={(r['design'],r['op'],r['gbps']):float(r['gops']) for r in data}
    require(len(by)==len(data)==216,'sweep count')
    raw=rows('core','block',ops,bw,stages)
    hand=list(csv.DictReader(open('handoff.csv')))
    for d in stages:
        for rate in bw:
            events=[r for r in hand if r['design']==d and int(r['gbps'])==rate]
            require(len(events)==5 and all(sum(int(r[k]) for r in events)==393216 for k in ('hit_bytes','prefetch_bytes')),'missing prefetched bytes')
    block=[]
    for d in stages:
        for b in bw:
            group=[raw[d,n,str(b)] for n in ops]
            cyc=sum(int(r['cycles']) for r in group)
            byte=sum(int(r['weight_bytes'])+int(r['ia_bytes']) for r in group)
            block.append(dict(design=d,gbps=b,cycles=cyc,ms=cyc*5e-6,input_bytes=byte,ops_per_byte=2*mac/byte,gops=2*mac/(cyc*5)))
    save(out/'block_bandwidth.csv',block)
    save(out/'gate_sparsity.csv',data)
    fig,(a,b)=plt.subplots(1,2,figsize=(12.8,5.35),gridspec_kw={'width_ratios':[1.15,1]})
    fig.subplots_adjust(top=.84,bottom=.24,left=.064,right=.973,wspace=.21)
    for ax in [a,b]:
        ax.grid(axis='y',color='#DFE7EC')
        ax.set_axisbelow(True)
        ax.set_ylabel('Effective throughput (GOPS)')
    x=np.arange(10,91,5)
    styles={'4':':','8':'--','16':'-','J1':(0,(4,1,1,1))}
    for i,d in enumerate(stages):
        for r,ls in styles.items():
            official=r=='J1'
            y=[by[d,n,r] for n in sparse]
            a.plot(x,y,color=colors[i],ls=ls,lw=2 if official else 1.45,
                   marker=marks[i] if official else None,ms=5,mec='white',mew=.55,zorder=5 if official else 3)
        series=[r for r in block if r['design']==d]
        y=[r['gops'] for r in series]
        b.plot(bw,y,color=colors[i],marker=marks[i],ms=6,mec='white',mew=.7,lw=2.2)
        b.annotate(f'{y[-1]:.0f}',(32,y[-1]),xytext=(5,0),textcoords='offset points',color=colors[i],weight='bold',va='center')
    a.set(xlim=(8,92),xticks=np.arange(10,91,10),xlabel='Shared BG sparsity',title='(a)   Controlled Gate sweep  ·  50 × 1024 × 4096')
    a.xaxis.set_major_formatter(PercentFormatter(100))
    a.set_ylim(bottom=0)
    a.legend(handles=[Line2D([],[],c='#34495B',ls=ls,marker='o' if k=='J1' else None,label='J1 MIG + DDR3' if k=='J1' else k+' GB/s') for k,ls in styles.items()],loc='upper left',frameon=False,fontsize=8.4)
    b.set(xlim=(0,36),xticks=[0,4,8,12,16,24,32],xlabel='Modeled core input bandwidth (GB/s)',title=r'(b)   Captured $\pi_{0.5}$ Block 9  ·  Cross-op prefetch')
    b.set_ylim(bottom=0);b.axvspan(4,8,color='#EFF6FA',zorder=-1)
    fig.legend(handles=[Line2D([],[],lw=2.6,c=c,label=l) for c,l in zip(colors,['D1   Dense · reload','D2   BG skip · reload','D3   Skip · reuse · snapshot · resident IA'])],loc='lower center',bbox_to_anchor=(.5,.075),ncol=3,frameon=False,fontsize=10)
    fig.text(.5,.036,'10 × 256 array at 200 MHz   /   Core RTL with modeled input service   /   (a) Markers: J1 MIG + DMA + DDR3    /    (b) Q → K → V and Gate → Up in all stages',ha='center',color='#445A68',fontsize=8.6)
    finish(fig,'fig7_evaluation')
def ablation():
    raw=rows('gate','block',ops,['J1'],stages[:2])
    require((old/'stage.txt').read_text().strip()=='complete','D3 incomplete')
    summary=[];details=[]
    for d in stages:
        for n in ops:
            if d=='D3':
                p=old/n/'resident'
                cy=json.loads((old/n/'cycles.json').read_text())
                require(cy['issues']==tasks[n]['issues'] and cy['ddr_write']==0,n)
                expected=cy['resident']
            else:
                p=out/'gate'/f'{d}_{n}_J1'/'board'
                expected=int(raw[d,n,'J1']['cycles'])
            j=json.loads((p/'result.json').read_text())
            require(j['confidence']=='High' and j['cycles']==expected and (p/'pin_audit.csv').exists(),p)
            details.append(dict(design=d,op=n,**{k:j[k] for k in ['cycles','core_w','core_mj','dynamic_w','dynamic_mj','confidence','match_pct','core_sim_pct']}))
        group=[r for r in details if r['design']==d]
        cyc=sum(r['cycles'] for r in group)
        mj=sum(r['core_mj'] for r in group)
        ms=cyc*5e-6
        summary.append(dict(design=d,cycles=cyc,ms=ms,gops=2*mac/(cyc*5),core_w=mj/ms,core_mj=mj,fpga_dynamic_mj=sum(r['dynamic_mj'] for r in group)))
    save(out/'board_energy.csv',summary);save(out/'board_operators.csv',details)
    fig,a=plt.subplots(figsize=(7.6,5.5));z=a.twinx()
    z.spines['right'].set_visible(True)
    x=np.arange(3)
    y=np.array([r['gops'] for r in summary]);e=np.array([r['core_mj'] for r in summary])
    a.bar(x,y,width=.54,color=['#9BA8B4','#E19A8C','#70AAC0'],edgecolor=colors,lw=1.6)
    a.grid(axis='y',color='#E0E9EF');a.set_axisbelow(True)
    a.set_ylim(0,max(y)*1.81);a.set_xlim(-.56,2.56)
    z.set_ylim(min(e)-2.55*max(np.ptp(e),.01),max(e)+.94*max(np.ptp(e),.01))
    z.plot(x,e,'o-',color='#B97615',mec='white',lw=2.4,ms=8)
    for i,r in enumerate(summary):
        a.text(i,y[i]+.045*max(y),f'{y[i]:.1f}',ha='center',weight='bold',fontsize=11)
        a.text(i,y[i]*.45,f'{y[i]/y[0]:.2f}×',ha='center',weight='bold')
        z.annotate(f"{e[i]:.3f} mJ\n{r['core_w']:.3f} W × {r['ms']:.2f} ms",(i,e[i]),xytext=(0,10),textcoords='offset points',ha='center',fontsize=8.6,color='#895310',weight='bold')
    a.set_xticks(x,['D1   Dense\nReload + DDR IA','D2   BG skip\nReload + DDR IA','D3   BG skip\nReuse + snapshot + resident IA'])
    a.set_ylabel('Effective throughput (GOPS)');z.set_ylabel('Core dynamic energy (mJ)',color='#995F09')
    a.set_title(r'V5   /   $\pi_{0.5}$ Block 9   ·   VC709 J1 MIG + DMA + DDR3',pad=20)
    fig.text(.5,-.037,'200 MHz  ·  Post-route functional SAIF  ·  D3 excludes IA fills  ·  No fixed bandwidth cap',ha='center',fontsize=8)
    finish(fig,'fig7b_mig_ddr3')
if __name__=='__main__':
    (evaluation if sys.argv[1]=='core' else ablation)()
