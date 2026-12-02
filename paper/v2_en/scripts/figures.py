#!/usr/bin/env python3
"""Render six vector figures from frozen records. No missing measurement is imputed."""
import csv, json, math
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from matplotlib.patches import Rectangle, FancyArrowPatch
P=Path(__file__).resolve().parents[1]
R=P.parents[1]
E=R/"v2/docs/evidence"
OUT=P/"figures"; OUT.mkdir(exist_ok=True)
C=dict(blue="#3F91AB",gray="#909DA7",red="#C8787B",green="#8FB986",purple="#9885C0",steel="#6A91AE",teal="#69A79E",gold="#D5A460",ink="#303941",edge="#56636C",grid="#E2E7EB",mem="#E7E6E6",pale="#E8F1F5",pe="#FFF2CC",post="#FCE4D6",palegreen="#EEF6EB")
plt.rcParams.update({"font.family":"sans-serif","font.sans-serif":["Arial","Liberation Sans","DejaVu Sans"],"font.size":7.4,"axes.labelsize":7.4,"axes.titlesize":7.6,"axes.linewidth":.65,"xtick.labelsize":7,"ytick.labelsize":7,"legend.fontsize":7,"svg.fonttype":"none","pdf.fonttype":42,"hatch.linewidth":.45,"axes.edgecolor":C["edge"],"text.color":C["ink"],"axes.labelcolor":C["ink"]})
def read(path):
    with path.open(newline="",encoding="utf-8") as f:return list(csv.DictReader(f))
def save(fig,name):
    fig.savefig(OUT/(name+".pdf"))
    fig.savefig(OUT/(name+".svg"))
    plt.close(fig)
def canvas(w=88,h=42):
    fig=plt.figure(figsize=(w/25.4,h/25.4)); ax=fig.add_axes([0,0,1,1]); ax.set(xlim=(0,w),ylim=(0,h)); ax.axis("off");return fig,ax
def box(ax,x,y,w,h,label,fc="white",fs=7.1,bold=False,lw=.65):
    ax.add_patch(Rectangle((x,y),w,h,facecolor=fc,edgecolor=C["edge"],lw=lw))
    if label:ax.text(x+w/2,y+h/2,label,ha="center",va="center",fontsize=fs,fontweight="bold" if bold else "normal")
def line(ax,pts,color=None,ls="-",lw=.8):
    ax.plot(*zip(*pts),color=color or C["edge"],ls=ls,lw=lw,solid_capstyle="butt")
def arrow(ax,pts,color=None,ls="-"):
    if len(pts)>2:line(ax,pts[:-1],color,ls)
    ax.add_patch(FancyArrowPatch(pts[-2],pts[-1],arrowstyle="-|>",mutation_scale=6,linewidth=.8,color=color or C["edge"],linestyle=ls,shrinkA=0,shrinkB=0))
def txt(ax,x,y,s,fs=7.1,ha="left",bold=False):
    ax.text(x,y,s,fontsize=fs,ha=ha,va="center",fontweight="bold" if bold else "normal")
def axis(ax,which="y"):
    ax.spines["top"].set_visible(False);ax.spines["right"].set_visible(False)
    ax.grid(axis=which,color=C["grid"],lw=.45);ax.set_axisbelow(True);ax.tick_params(length=2.4,width=.65,pad=2)
# Fig.1: deployment context and native BG distribution.
fig,ax=canvas(h=41)
txt(ax,1,38.5,"(a) VLA workload",bold=True)
box(ax,1.5,28,18,7,"Image / text",C["mem"])
box(ax,24,28,17,7,"VLM\nA8W8",C["pale"],bold=True)
box(ax,24,15,17,9,"Action expert\nA8W4",C["pe"],bold=True)
box(ax,1.5,15,18,8,"Noisy actions",C["mem"])
box(ax,24,4,17,6,"Action chunk",C["post"])
arrow(ax,[(19.5,31.5),(24,31.5)]);arrow(ax,[(32.5,28),(32.5,24)])
arrow(ax,[(19.5,19),(24,19)]);arrow(ax,[(32.5,15),(32.5,10)])
arrow(ax,[(41,19.5),(44,19.5),(44,12),(10.5,12),(10.5,15)],C["blue"],"--")
txt(ax,1.5,8.3,"10 denoising",fs=7);txt(ax,1.5,5.3,"steps",fs=7)
txt(ax,51,38.5,"(b) Native gate trace",bold=True)
a=fig.add_axes([.64,.24,.32,.59]);vals=[1.32,2.33,10.63,93.81];xx=np.arange(4)
a.bar(xx,vals,color=[C["steel"]]*3+[C["blue"]],edgecolor=C["edge"],linewidth=.35,width=.65)
for i,v in enumerate(vals):a.text(i,v+3,f"{v:.1f}",ha="center",fontsize=7)
a.set(xticks=xx,xticklabels=["BG0","BG1","BG2","BG3"],ylim=(0,115),yticks=[0,50,100],ylabel="Shared skip (%)");axis(a)
txt(ax,71,2.7,"Overall: 27.02%",ha="center",bold=True)
save(fig,"fig1_motivation")
# Fig.2: exact product fields and independent accumulators.
fig,ax=canvas(h=41)
txt(ax,1,38.8,"(a) Exact magnitude packing",bold=True)
# Input fields use schematic spacing, but offsets are exact.
for x,w,lab,fc in [(2,8,"u1",C["pale"]),(10,16,"0",C["mem"]),(26,8,"u0",C["pale"])]:
 box(ax,x,28,w,5,lab,fc)
txt(ax,2,25.8,"A offsets: 18, 0")
for i,lab in enumerate(["v2","v1","v0"]):
 box(ax,2+i*11,17,9,5,lab,C["pale"])
 if i<2:box(ax,11+i*11,17,2,5,"",C["mem"])
txt(ax,2,14.7,"B offsets: 12, 6, 0")
box(ax,39,18,11,14,"DSP\n48E1",C["pe"],bold=True)
arrow(ax,[(34,30.5),(39,30.5)]);arrow(ax,[(33,19.5),(39,19.5)])
txt(ax,54,38.8,"(b) Local lane",bold=True)
box(ax,54,27,32,6,"Extract six-bit field",C["pale"])
box(ax,54,17,32,6,"Restore sign (XOR)",C["post"])
box(ax,54,7,32,6,"Fabric ACC16",C["pe"],bold=True)
arrow(ax,[(70,27),(70,23)]);arrow(ax,[(70,17),(70,13)])
arrow(ax,[(86,10),(87,10),(87,14.8),(79,14.8),(79,13)])
arrow(ax,[(50,25),(52,25),(52,30),(54,30)])
for i,lab in enumerate(["u1v2","u1v1","u1v0","u0v2","u0v1","u0v0"]):
 box(ax,2+i*8,5,8,5,lab,C["pale"] if i<3 else C["pe"],fs=7)
 txt(ax,6+i*8,2.3,f"{35-6*i}:{30-6*i}",fs=7,ha="center")
arrow(ax,[(44.5,18),(44.5,12),(26,12),(26,10)])
txt(ax,70,2.6,"Six independent lanes",ha="center",fs=7)
save(fig,"fig2_packing")
# Fig.3: original implemented core; no SSS/IAG or source ASIC capacities.
fig,ax=canvas(h=53)
box(ax,1,47,86,5,"External scheduler: load / compute / bank / plane",C["mem"],bold=True)
box(ax,1,5,86,39,"",fc="white",lw=.85)
# Left: memory and front end with explicit functions.
box(ax,3,33,23,8,"IA BRAM\nping / pong",C["mem"],bold=True)
box(ax,3,17,23,8,"Weight BRAM\nresident tiles",C["mem"],bold=True)
box(ax,30,31,23,11,"16-K window\nBG mask / index",C["pale"],bold=True)
box(ax,30,17,23,8,"Indexed W read",C["pale"])
arrow(ax,[(26,37),(30,37)],C["blue"]);arrow(ax,[(41.5,31),(41.5,25)],C["blue"])
arrow(ax,[(26,21),(30,21)],C["blue"])
# Right: repeated PE tiles, with distinct operand entry buses.
box(ax,57,17,17,25,"",C["pe"])
txt(ax,65.5,39.5,"8 x 256",ha="center",bold=True)
for i in range(3):
 for j in range(2):box(ax,58.4+7.2*j,21+4.4*i,6.6,3.6,"PE",fc="white",fs=7,lw=.45)
txt(ax,65.5,18.8,"DSP / ACC16",ha="center",fs=7)
arrow(ax,[(53,36.5),(57,36.5)],C["blue"]);arrow(ax,[(53,21),(57,21)])
box(ax,77,31,8,11,"ACC\nsnap.",C["post"],fs=7)
box(ax,77,17,8,9,"L64\ndrain",C["post"],fs=7)
arrow(ax,[(74,36.5),(77,36.5)]);arrow(ax,[(81,31),(81,26)])
arrow(ax,[(14.5,47),(14.5,41)],ls="--")
arrow(ax,[(41.5,47),(41.5,42)],ls="--")
arrow(ax,[(65.5,47),(65.5,42)],ls="--")
arrow(ax,[(81,47),(81,42)],ls="--")
box(ax,28,7,40,6,"Sign-extended partial sums",C["post"])
arrow(ax,[(81,17),(81,10),(68,10)])
txt(ax,1.5,2.5,"Outside core: radix-4 and cross-K reconstruction",fs=7)
save(fig,"fig3_architecture")
# Fig.4: relative time, illustrative intervals and weight traversal.
fig,ax=canvas(h=42)
txt(ax,1,39.5,"(a) Serial drain",bold=True);txt(ax,45,39.5,"(b) ACC snapshot",bold=True)
for x in [1,45]:
    txt(ax,x,31,"Compute");txt(ax,x,23,"Drain")
for i in range(3):
 x=12+i*10;box(ax,x,29,6,4,f"C{i}",C["blue"],fs=7);box(ax,x+6,21,4,4,f"D{i}",C["red"],fs=7)
 x=56+i*6;box(ax,x,29,6,4,f"C{i}",C["blue"],fs=7);box(ax,x+6,21,4,4,f"D{i}",C["red"],fs=7)
arrow(ax,[(11,18),(43,18)]);arrow(ax,[(55,18),(86,18)])
txt(ax,1,14.5,"(c) Weight-resident traversal",bold=True)
box(ax,2,3,19,7,"W tile\nload once",C["mem"],fs=7,bold=True)
line(ax,[(21,6.5),(23,6.5),(23,11),(84,11)],C["green"])
for i in range(7):
 x=25+i*8.5;box(ax,x,2,7.5,6,f"M{i}\n{2 if i==6 else 8}",C["pale"],fs=7);arrow(ax,[(x+3.75,11),(x+3.75,8)],C["green"])
save(fig,"fig4_pipeline")
# Fig.5: measured synthetic input, no extrapolated measurements.
g=read(E/"gate_acc_snapshot_6a37d3b/metrics.csv")
d0=next(r for r in g if r["profile"]=="high" and r["schedule"]=="reload" and r["mode"]=="dense")
base=int(d0["cycles"]); schedules=["reload","resident","snapshot_resident"]
rates=[];cy=[]
for profile in ["low","high"]:
 rows=[next(r for r in g if r["profile"]==profile and r["schedule"]==s and r["mode"]=="skip") for s in schedules]
 rates.append(float(rows[0]["bg_percent"]));cy.append([int(r["cycles"]) for r in rows])
# Matched-suite BG50, explicitly distinguished from the archived Phase-P BG50.
mid=[92841,93273,84799]
doc=(E/"gate_snapshot_bg50_35238ba/README.md").read_text()
assert all(f"{n:,}" in doc for n in mid)
rates.insert(1,50);cy.insert(1,mid);cy=np.array(cy)
assert base==173481 and list(cy[-1])==[69045,29785,21311]
fig,axs=plt.subplots(1,2,figsize=(88/25.4,43/25.4),gridspec_kw={"width_ratios":[1.05,1]})
a,b=axs;axis(a);axis(b)
s=np.linspace(0,91,120);a.plot(s,1/(1-s/100),ls=":",color=C["edge"],lw=.85)
a.axhline(1,color=C["gray"],ls="--",lw=.9,label="B0")
for j,(col,m,name) in enumerate([(C["red"],"^","B1"),(C["green"],"D","B2"),(C["blue"],"o","B3")]):
 a.plot(rates,base/cy[:,j],ls="none",marker=m,color=col,ms=4,label=name)
a.set(xlim=(0,100),ylim=(0,11.6),xticks=[0,50,100],yticks=[0,5,10],xlabel="BG skip (%)",ylabel="Speedup")
a.legend(ncol=2,frameon=False,loc="upper left",handletextpad=.15,columnspacing=.45,borderaxespad=.1)
high=[next(r for r in g if r["profile"]=="high" and r["schedule"]==s and r["mode"]=="skip") for s in schedules]
left=np.zeros(3);xx=np.arange(3)
for k,col,lab in [("compute_cycles",C["blue"],"Compute"),("exposed_drain_cycles",C["red"],"Drain"),("load_only_cycles",C["purple"],"Load")]:
 v=np.array([int(r[k])/1000 for r in high]);b.bar(xx,v,bottom=left,width=.65,color=col,edgecolor=C["edge"],lw=.3,label=lab);left+=v
for i,r in enumerate(high):
 assert int(r["compute_cycles"])+int(r["exposed_drain_cycles"])+int(r["load_only_cycles"])+int(r["control_cycles"])==int(r["cycles"])
 b.text(i,left[i]+2,f'{int(r["cycles"])/1000:.1f}',ha="center",fontsize=7)
b.set(xticks=xx,xticklabels=["B1","B2","B3"],ylim=(0,100),yticks=[0,25,50,75],ylabel="Cycles (k)")
b.legend(frameon=False,loc="upper right",fontsize=7,handlelength=.9,borderaxespad=.1)
fig.subplots_adjust(left=.13,right=.98,top=.97,bottom=.21,wspace=.59)
save(fig,"fig5_controlled")
# Fig.6: nine operators, including O; weighted block aggregate.
ops=read(E/"phaseq_pv_paired_17e4a80/expert_paired/operators.csv")
blocks=read(E/"phaseq_pv_paired_17e4a80/expert_paired/block.csv")
names=["q_proj","k_proj","v_proj","qk","pv","o_proj","gate_proj","up_proj","down_proj"]
labels=["Q","K","V","QK","PV","O","Gate","Up","Down"]
profiles=["dense_l64","skip_l64","skip_l64_snapshot_reuse"]
fig,axs=plt.subplots(2,1,figsize=(88/25.4,56/25.4),gridspec_kw={"height_ratios":[2,1]})
a,b=axs;axis(a);axis(b)
for j,(profile,col,hatch) in enumerate(zip(profiles,[C["gray"],C["red"],C["blue"]],["//","..",""])):
 rs=[next(r for r in ops if r["operator"]==n and r["profile"]==profile) for n in names]
 block=next(r for r in blocks if r["profile"]==profile)
 assert sum(int(r["op_cycles"]) for r in rs)==int(block["block_cycles"])
 assert sum(int(r["logical_macs"]) for r in rs)==int(block["block_macs"])
 assert math.isclose(2*int(block["block_macs"])*.2/int(block["block_cycles"]),float(block["gops"]),rel_tol=1e-8)
 a.bar(np.arange(9)+(j-1)*.25,[float(r["gops"]) for r in rs],width=.24,color=col,edgecolor=C["edge"],lw=.35,hatch=hatch,label=["Dense","Skip","Full"][j])
 b.bar(j,float(block["gops"]),width=.56,color=col,edgecolor=C["edge"],lw=.35,hatch=hatch)
 b.text(j,float(block["gops"])+8,f'{float(block["gops"]):.1f}',ha="center",fontsize=7)
a.set(xticks=np.arange(9),xticklabels=labels,ylim=(0,365),yticks=[0,100,200,300],ylabel="GOPS")
a.legend(frameon=False,ncol=3,loc="upper left",columnspacing=.6,handlelength=1.2)
b.set(xticks=np.arange(3),xticklabels=["Dense","Skip","Full"],ylim=(0,280),yticks=[0,100,200],ylabel="Block GOPS")
fig.subplots_adjust(left=.16,right=.98,top=.98,bottom=.12,hspace=.5)
save(fig,"fig6_workload")
summary={"scope":"archived RTL replay and structural derivations only","dense_reference_cycles":base,
"gate_rates_pct":rates,"gate_cycles":cy.tolist(),"high_common_speedup":base/int(cy[-1,-1]),
"high_effective_gops":2*50*720*2048*.2/int(cy[-1,-1]),"expert_block_gops":[float(r["gops"]) for r in blocks]}
(OUT/"derived.json").write_text(json.dumps(summary,indent=2)+"\n")
