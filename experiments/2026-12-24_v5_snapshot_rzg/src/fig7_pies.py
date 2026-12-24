"""FPGA dynamic power and energy for the same windows as Fig. 7b."""
import csv, json, math
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle
root=Path(__file__).resolve().parents[1]
old=root.parent/'pi05_power_b.ttOhteZV'
def read(name):
    with (root/name).open() as f:
        return list(csv.DictReader(f))
ops=read('board_operators.csv')
stages=read('board_energy.csv')
assert [s['design'] for s in stages]==['D1','D2','D3']
labels=['GEMM core','DDR PHY','MIG excl. PHY','DMA reader','Reorder','Other logic']
colors=['#186782','#CB654A','#E8B052','#408F80','#8071AC','#8D9CA7']
rows=[]
for s in stages:
    d=s['design']
    names=[o['op'] for o in ops if o['design']==d]
    assert len(set(names))==len(names)==9
    reports=[]
    for n in names:
        folder=old/n/'resident' if d=='D3' else root/'gate'/f'{d}_{n}_J1'/'board'
        r=json.loads((folder/'result.json').read_text())
        assert r['confidence']=='High'
        reports.append(r)
    ms=sum(r['cycles'] for r in reports)*5e-6
    assert math.isclose(ms,float(s['ms']))
    def energy(name):
        value=sum(r[name+'_w']*r['cycles']*5e-6 for r in reports)
        assert math.isclose(value,sum(r[name+'_mj'] for r in reports))
        return value
    total=energy('dynamic')
    assert math.isclose(total,float(s['fpga_dynamic_mj']))
    # I/O is a resource view overlapping this hierarchy. Never add it again.
    parts=[energy('core'),energy('phy'),energy('memory')-energy('phy'),energy('reader'),energy('reorder')]
    parts.append(total-sum(parts))
    assert min(parts)>=0
    for label,mj in zip(labels,parts):
        rows.append(dict(design=d,component=label,average_w=mj/ms,energy_mj=mj,percent=100*mj/total))
with (root/'board_breakdown.csv').open('w',newline='') as f:
    w=csv.DictWriter(f,fieldnames=rows[0]);w.writeheader();w.writerows(rows)
ink='#192E3E'
plt.rcParams.update({'font.family':'DejaVu Sans','pdf.fonttype':42,'svg.fonttype':'none','text.color':ink})
for metric,key,unit in [('power','average_w','W'),('energy','energy_mj','mJ')]:
    fig=plt.figure(figsize=(12,6.5))
    title='Average FPGA dynamic power' if metric=='power' else 'FPGA dynamic energy per block'
    fig.text(.5,.94,title+r'   ·   $\pi_{0.5}$ Block 9',ha='center',fontsize=17,weight='bold')
    for i,(s,desc) in enumerate(zip(stages,['Dense · reload · DDR IA','BG skip · reload · DDR IA','BG skip · reuse · snapshot · resident IA'])):
        d=s['design'];cx=(i+.5)/3
        group=[r for r in rows if r['design']==d]
        total=sum(r[key] for r in group)
        fig.text(cx,.872,d,ha='center',fontsize=14,weight='bold')
        fig.text(cx,.835,desc,ha='center',fontsize=9.5)
        ax=fig.add_axes([cx-.126,.41,.252,.425])
        ax.pie([r[key] for r in group],colors=colors,radius=1.16,startangle=90,counterclock=False,
               wedgeprops=dict(width=.56,edgecolor='white',linewidth=.55),
               autopct=lambda p:f'{p:.1f}%' if p>15 else '',pctdistance=.758,
               textprops=dict(color='white',fontsize=10,weight='bold'))
        ax.text(0,0,f'{total:.3f} {unit}',ha='center',va='center',fontsize=12,weight='bold')
        for j,(r,c) in enumerate(zip(group,colors)):
            y=.382-j*.048
            fig.add_artist(Rectangle((cx-.137,y-.008),.009,.016,transform=fig.transFigure,color=c))
            for x,t,align in [(-.119,r['component'],'left'),(.065,f"{r[key]:.3f} {unit}",'right'),(.137,f"{r['percent']:.1f}%",'right')]:
                fig.text(cx+x,y,t,ha=align,va='center',fontsize=10)
    fig.text(.5,.048,'200 MHz   ·   Post-route SAIF   ·   D3 excludes IA fills   ·   Excludes static power and off-chip DRAM',ha='center',fontsize=9,color='#445A68')
    for ext in ['png','pdf','svg']:
        fig.savefig(root/'figures'/f'fig7b_{metric}_breakdown.{ext}',dpi=300)
    plt.close(fig)
