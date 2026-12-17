"""Join verified seven-rate and extension data, checking traffic and prefetch accounting."""
import csv,os,sys
from pathlib import Path as P
from measure_fig import ops,save,stages,tasks,bw,require
prev=P(os.environ['CHAIN'])
def read(p):
    with p.open() as f:return list(csv.DictReader(f))
def combine(name):
    ext=P('low_'+name)
    if not ext.exists():P(name).rename(ext)
    a=read(prev/name)
    b=read(ext)
    require(set(a[0])==set(b[0]),name)
    require({float(r['gbps']) for r in b}=={.5,1},name)
    result=sorted(a+b,key=lambda r:(float(r['gbps']),r['design'],list(ops).index(r['op'])))
    save(P(name),result)
    return result
if sys.argv[1]=='plot':
    from plot import evaluation
    evaluation()
    sys.exit()
block=combine('core_block.csv')
hand=combine('handoff.csv')
summary=[]
for rate in bw:
    for d in stages:
        def select(rows):return [r for r in rows if r['design']==d and float(r['gbps'])==rate]
        g=select(block)
        h=select(hand)
        require([r['op'] for r in g]==list(ops) and len(h)==5,(rate,d))
        require(all(sum(int(r[k]) for r in h)==393216 for k in ('prefetch_bytes','hit_bytes')),(rate,d))
        c=sum(int(r['cycles']) for r in g)
        w=sum(int(r['weight_bytes']) for r in g)
        a=sum(int(r['ia_bytes']) for r in g)
        require(c*rate*5>=w+a,'credit overrun')
        require(sum(int(r['issues']) for r in g)==(1679360 if d=='D1' else 811490),'issue count')
        require(w==sum(tasks[n]['wb']*64*(1 if d=='D3' else tasks[n]['slabs']) for n in ops),'weight traffic')
        require(a==sum((0 if d=='D3' else tasks[n]['units']*10*tasks[n]['k']) for n in ops),'IA traffic')
        summary.append(dict(gbps=rate,design=d,cycles=c,latency_ms=c*5e-6,gops=2147123200/(5*c),
            weight_bytes=w,ia_bytes=a,exposed_prefetch_cycles=sum(int(r['exposed_prefetch_cycles']) for r in h)))
save(P('nine_bandwidth.csv'),summary)
from plot import plt,colors,marks,finish
fig,ax=plt.subplots(figsize=(7.8,4.5),layout='constrained')
for i,d in enumerate(stages):
    series=[r['gops'] for r in summary if r['design']==d]
    ax.plot(bw,series,marker=marks[i],lw=2.1,color=colors[i],mec='white',mew=.6,
            label=['D1  Dense, reload','D2  Skip, reload','D3  Skip, reuse, snapshot, resident IA'][i])
ax.set_xscale('log',base=2)
ax.set_xticks(bw,[str(b) for b in bw])
ax.set_ylim(bottom=0)
ax.set_xlabel('Modeled core input bandwidth (GB/s, log scale)')
ax.set_ylabel('Effective throughput (GOPS)')
ax.set_title('V5   /   Captured π0.5 Block 9   ·   200 MHz RTL simulation')
ax.grid(axis='y',color='#E0E9EF')
ax.legend(frameon=False,loc='upper left')
ax.text(.99,.025,'All stages prefetch Q → K → V and Gate → Up',ha='right',transform=ax.transAxes,fontsize=8)
finish(fig,'fig7_bandwidth')
