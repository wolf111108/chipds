#!/usr/bin/env python3
"""Regenerate the Chinese paper's exact vector figures from bundled evidence.

Usage: python3 paper/scripts/generate_figures.py
Dependencies: Python 3, matplotlib, numpy, Inkscape; a CJK font (Noto Sans CJK preferred).
All CSVs are copied verbatim from the pinned repository snapshot; see
paper/data/raw/manifest.json. No experimental measurement is synthesized here.
"""
from pathlib import Path
import csv
import json
import math
import shutil
import subprocess
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib import font_manager
from matplotlib.patches import Rectangle, FancyArrowPatch

PAPER = Path(__file__).resolve().parents[1]
DATA = PAPER / 'data' / 'raw'
OUT = PAPER / 'figures'
PREVIEW = OUT / 'previews'
OUT.mkdir(exist_ok=True)
PREVIEW.mkdir(exist_ok=True)

COL = dict(ours='#3F91AB', baseline='#909DA7', sparse='#8FB986',
           coral='#C8787B', purple='#9885C4', pale='#EAF3F6',
           dark='#303A41', grid='#D9DFE2', muted='#596770',
           light='#F3F5F6', greenlight='#EDF4EB', purplelight='#F1EDF7')

available = {f.name for f in font_manager.fontManager.ttflist}
for name in ['Noto Sans CJK SC', 'Noto Sans CJK JP', 'Source Han Sans SC',
             'WenQuanYi Zen Hei', 'Microsoft YaHei', 'SimHei']:
    if name in available:
        CJK_FONT = name
        break
else:
    raise RuntimeError('Install a CJK font, e.g. fonts-noto-cjk, before plotting.')

plt.rcParams.update({
    'font.family': CJK_FONT, 'font.size': 7.4,
    'axes.labelsize': 7.4, 'axes.titlesize': 7.8,
    'xtick.labelsize': 7, 'ytick.labelsize': 7,
    'legend.fontsize': 7, 'axes.linewidth': .65,
    'axes.edgecolor': COL['dark'], 'text.color': COL['dark'],
    'axes.labelcolor': COL['dark'], 'xtick.color': COL['dark'],
    'ytick.color': COL['dark'], 'pdf.fonttype': 42,
    'svg.fonttype': 'path', 'svg.hashsalt': 'chipds-tcas2-zh',
    'savefig.facecolor': 'white', 'figure.facecolor': 'white',
    'axes.unicode_minus': False, 'mathtext.fontset': 'dejavusans',
})

def read_csv(name):
    with (DATA / name).open(encoding='utf-8', newline='') as f:
        return list(csv.DictReader(f))

def save(fig, name):
    # Fixed physical dimensions support direct single-/double-column inclusion.
    fig.savefig(OUT / (name + '.svg'), metadata={'Date': None})
    # Importing Matplotlib's CJK CID-font PDF into XeLaTeX can corrupt the
    # glyph mapping in some PDF readers. The SVG has all text outlined, so
    # export it to a font-free vector PDF instead of embedding those fonts.
    inkscape = shutil.which('inkscape')
    if not inkscape:
        raise RuntimeError('Install Inkscape for robust vector PDF export; SVG was generated.')
    subprocess.run([inkscape, str(OUT / (name + '.svg')),
                    '--export-type=pdf',
                    '--export-filename=' + str(OUT / (name + '.pdf'))],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    fig.savefig(PREVIEW / (name + '.png'), dpi=210)
    plt.close(fig)

def box(ax, x, y, w, h, label='', fc='white', fs=7, lw=.7, ec=None,
        weight='normal', align='center', style='solid'):
    p = Rectangle((x, y), w, h, fc=fc, ec=ec or COL['dark'], lw=lw,
                  linestyle=style, zorder=2)
    ax.add_patch(p)
    if label:
        ax.text(x + (w/2 if align == 'center' else .5), y+h/2, label,
                ha=align, va='center', fontsize=fs, fontweight=weight,
                linespacing=1.3, zorder=4)
    return p

def arrow(ax, points, color=None, lw=.8, dashed=False, head=6):
    color = color or COL['dark']
    for a,b in zip(points[:-2], points[1:-1]):
        ax.plot([a[0],b[0]],[a[1],b[1]],color=color,lw=lw,
                ls='--' if dashed else '-',zorder=3)
    a,b=points[-2:]
    ax.add_patch(FancyArrowPatch(a,b,arrowstyle='-|>',mutation_scale=head,
        linewidth=lw,color=color,linestyle='--' if dashed else '-',
        shrinkA=0,shrinkB=0,zorder=3))

def tidy(ax):
    ax.spines[['top','right']].set_visible(False)
    ax.tick_params(length=2.6, width=.6)
    ax.grid(axis='y',color=COL['grid'],lw=.5,zorder=0)
    ax.set_axisbelow(True)

def fig_sparsity():
    rows=read_csv('phasep_issue_prediction.csv')
    totals=[]
    for g in range(4):
        r=[x for x in rows if int(x['plane'])==g]
        dense=sum(int(x['dense_issues']) for x in r)
        sparse=sum(int(x['predicted_sparse_issues']) for x in r)
        totals.append((dense,sparse))
    frac=np.array([1-s/d for d,s in totals])*100
    aggregate=(1-sum(s for d,s in totals)/sum(d for d,s in totals))*100
    fig=plt.figure(figsize=(7.16,2.38))
    a=fig.add_axes([.015,.08,.57,.84]); a.set_xlim(0,60); a.set_ylim(0,30); a.axis('off')
    a.text(0,30,'(a) 补偿数位决定共享判零',fontsize=8,fontweight='bold',va='top')
    a.text(.2,25.5,'A = −4',fontsize=8,fontweight='bold',va='center')
    a.text(.2,21.2,'二位字段',fontsize=7.2,va='center')
    a.text(.2,16.9,'有符号数位',fontsize=7.2,va='center')
    a.text(.2,12.7,'位权',fontsize=7.2,va='center')
    for i,(raw,dig,wt) in enumerate(zip(['11','11','11','00'],['0','0','0','−4'],['64','16','4','1'])):
        x=13+i*7.7
        a.text(x+3.3,25.5,f'g = {3-i}',ha='center',fontsize=6.8,color=COL['muted'])
        box(a,x,19.5,6.6,3.4,raw,fc=COL['light'],fs=8)
        box(a,x,15.2,6.6,3.4,dig,fc=COL['greenlight'] if i<3 else COL['pale'],fs=8,
            ec=COL['sparse'] if i<3 else COL['ours'],weight='bold')
        a.text(x+3.3,12.7,wt,ha='center',fontsize=7.2)
    a.text(47.2,21.2,'取反',fontsize=6.8,va='center')
    a.text(47.2,17.1,'最低组 +1\n再恢复符号',fontsize=6.8,va='center',linespacing=1.2)
    a.text(.2,8.4,'共享规则',fontsize=7.2,fontweight='bold',va='center')
    box(a,13,5.6,43,5.4,'同一 g、k 的 P 个有效词元数位全为 0',fc=COL['greenlight'],fs=7.3)
    arrow(a,[(34.5,5.6),(34.5,3.4)],color=COL['sparse'])
    a.text(34.5,1.6,'跳过该 K 的权重行读与整个 P×C 外积',ha='center',fontsize=7.2)
    ax=fig.add_axes([.66,.21,.325,.66])
    tidy(ax)
    bars=ax.bar(np.arange(4),frac,width=.55,color=[COL['baseline']]*3+[COL['sparse']],zorder=3)
    ax.set_ylim(0,109); ax.set_yticks([0,25,50,75,100]);ax.set_yticklabels(['0','25','50','75','100'])
    ax.set_xticks(range(4),['g=0','g=1','g=2','g=3'])
    ax.set_ylabel('共享可跳组占比（%）',labelpad=3)
    for b,v in zip(bars,frac):
        ax.text(b.get_x()+b.get_width()/2,v+3,f'{v:.2f}',ha='center',va='bottom',fontsize=7.1)
    ax.set_title('(b) 原生轨迹的四平面统计',loc='left',fontweight='bold',pad=5)
    fig.text(.66,.065,f'P=8；10 步、560 块；合计 {aggregate:.2f}%',fontsize=6.9)
    save(fig,'fig1_sparsity_mechanism')
    return {'native_skip_pct_by_plane':frac.tolist(),'native_skip_pct':aggregate,
            'dense_issues_by_plane':[x[0] for x in totals],
            'sparse_issues_by_plane':[x[1] for x in totals]}

def fig_architecture():
    fig=plt.figure(figsize=(7.16,2.85))
    ax=fig.add_axes([.005,.01,.99,.98]);ax.set_xlim(0,100);ax.set_ylim(0,41);ax.axis('off')
    box(ax,.6,.8,80.3,36.9,fc='white',ec=COL['dark'],lw=1)
    ax.text(1.6,40.2,'ACC16/L64 核内实现',fontsize=8.4,fontweight='bold',va='top')
    ax.text(54,40.1,'P=8，C=256，K≤768',fontsize=7.5,va='top')
    ax.text(83.1,40.1,'核外消费路径',fontsize=8.1,fontweight='bold',va='top')

    # Separate halves and repeated physical stripes make the storage layout explicit.
    box(ax,2.1,28.7,23,7.2,fc=COL['light'])
    ax.text(13.6,34.6,'激活缓存 256 KiB',ha='center',fontsize=7.6,fontweight='bold')
    box(ax,3.2,29.8,10,3,'半区 0',fc='white',fs=6.8)
    box(ax,14,29.8,10,3,'半区 1',fc='white',fs=6.8)
    box(ax,2.1,18.6,23,7.2,fc=COL['light'])
    ax.text(13.6,24.5,'权重缓存 1 MiB',ha='center',fontsize=7.6,fontweight='bold')
    box(ax,3.2,19.7,10,3,'半区 0',fc='white',fs=6.8)
    box(ax,14,19.7,10,3,'半区 1',fc='white',fs=6.8)
    ax.text(13.6,27.3,'A8/W4 各装载一次，复用四平面',ha='center',fontsize=6.4,color=COL['muted'])

    box(ax,28.4,28.7,21.2,7.2,'16-K 条带并行读取\n数位补偿 + P 词元判零',fc=COL['greenlight'],fs=7)
    box(ax,28.4,17.7,21.2,7.2,'16 位掩码 + 优先选址\n保留绝对 K 地址',fc=COL['greenlight'],fs=7)
    arrow(ax,[(25.1,32.4),(28.4,32.4)],color=COL['ours'],lw=1)
    arrow(ax,[(39,28.7),(39,24.9)],color=COL['sparse'],lw=1)
    ax.text(39.8,26.5,'有效位置',fontsize=6.1)
    arrow(ax,[(28.4,21.2),(25.1,21.2)],color=COL['sparse'],lw=1)
    ax.text(26.65,22.3,'K',ha='center',fontsize=6.8)

    # A real packing cluster is expanded; repeated symbols represent the array.
    box(ax,53,12.2,25.7,23.7,fc=COL['pale'],ec=COL['ours'],lw=.9)
    ax.text(65.85,34.6,'4 对词元 × 85 个 2×3 簇',ha='center',fontsize=7.3,fontweight='bold')
    ax.text(65.85,32.2,'每簇 1 DSP / 6 独立乘积',ha='center',fontsize=6.5)
    for i in range(4):
        y=27.7-i*3.1
        box(ax,54.3,y,6.2,2.4,'2×3',fc='white',fs=6.4)
        ax.text(62.3,y+1.2,'⋯',ha='center',va='center',fontsize=8)
        box(ax,64.2,y,6.2,2.4,'2×3',fc='white',fs=6.4)
        box(ax,72,y,5.3,2.4,'尾列',fc=COL['purplelight'],fs=6.0)
    ax.text(65.85,16.1,'340 DSP + 8 个逻辑乘法通道',ha='center',fontsize=6.3)
    box(ax,54.3,12.9,23.1,2.4,'2,048 个有符号 ACC16',fc='white',fs=6.5)
    # Broadcast vectors run alongside, rather than through, the controller.
    arrow(ax,[(49.6,32),(53,32)],color=COL['ours'],lw=1)
    arrow(ax,[(25.1,23.8),(26.7,23.8),(26.7,36.9),(51.2,36.9),(51.2,27.6),(53,27.6)],color=COL['coral'],lw=1)
    ax.text(50.35,29.4,'W4',ha='center',va='center',fontsize=5.6,color=COL['coral'],rotation=90)
    arrow(ax,[(49.6,20.5),(53,20.5)],color=COL['sparse'],lw=.75,dashed=True)

    box(ax,2.1,9.8,23,6.3,'控制与半区所有权\n计算 / 排出互斥',fc='white',fs=7)
    ax.text(13.6,7.8,'下一块装载可与当前块重叠',ha='center',fontsize=6.2,color=COL['muted'])
    arrow(ax,[(25.1,13),(27.1,13),(27.1,18.9),(28.4,18.9)],dashed=True)
    box(ax,29,2.1,49.7,7.5,'64 路按列排出：每平面 32 有效拍 / 39 总拍\nACC16 符号扩展为 ACC32；提供反量化支路',fc=COL['purplelight'],fs=7)
    arrow(ax,[(66,12.2),(66,9.6)],color=COL['purple'],lw=1)

    box(ax,83.3,23.2,16,13,'四平面按\n1、4、16、64\n加权重建\n跨 K 块合并\n统一反量化',fc='white',fs=7,style='dashed')
    arrow(ax,[(78.7,5.9),(81.9,5.9),(81.9,29.7),(83.3,29.7)],color=COL['purple'],lw=1)
    ax.text(84.1,7.6,'整数部分和',fontsize=6.4,color=COL['purple'])
    ax.text(91.3,19.7,'核外重建 / 写回\n单独计时',ha='center',fontsize=6.8,color=COL['muted'],linespacing=1.4)
    ax.text(2.1,3.3,'输入：完整 A8 / W4\n最高 136 B/拍',fontsize=6.6,color=COL['muted'],linespacing=1.4)
    save(fig,'fig2_architecture')

def fig_packing():
    fig=plt.figure(figsize=(3.5,1.43))
    ax=fig.add_axes([.015,.015,.97,.97]);ax.set_xlim(0,60);ax.set_ylim(0,22);ax.axis('off')
    ax.text(0,21.2,'六槽精确乘积打包（幅值通路）',fontsize=7.7,fontweight='bold',va='top')
    ax.text(30,16.4,r'$U=u_0+2^{18}u_1,\quad V=v_0+2^6v_1+2^{12}v_2$',ha='center',fontsize=7.7)
    for k in range(6):
        r,c=divmod(k,3)
        box(ax,1+k*9.6,7.6,9.6,4.8,rf'$u_{r}v_{c}$',
            fc=COL['pale'] if r==0 else COL['greenlight'],fs=7.5)
        ax.text(1+k*9.6,5.5,str(k*6),ha='center',fontsize=6.2)
    ax.text(58.6,5.5,'36',ha='center',fontsize=6.2)
    ax.text(30,1.4,'0≤u≤4，0≤v≤8；每项≤32，占 6 位',ha='center',fontsize=7)
    save(fig,'fig_packing_slots')

def fig_performance():
    r64=read_csv('l64_bandwidth.csv');r32=read_csv('l32_bandwidth.csv')
    fig=plt.figure(figsize=(7.16,2.18))
    ax=fig.add_axes([.075,.23,.40,.64]);tidy(ax)
    for rows,color,marker,label,style in [(r32,COL['baseline'],'s','L32','--'),(r64,COL['ours'],'o','L64','-')]:
        r=[x for x in rows if x['mode']=='skip']
        x=[int(v['gbps']) for v in r];y=[float(v['speedup_vs_dense']) for v in r]
        ax.plot(x,y,marker=marker,color=color,label=label,lw=1.5,ms=3.5,ls=style,zorder=4)
    ax.set_xscale('log',base=2);ax.set_xticks([2,4,8,16,32,64,128],['2','4','8','16','32','64','128'])
    ax.set_ylim(.96,1.99);ax.set_yticks([1,1.25,1.5,1.75,2]);ax.set_xlabel('输入服务预算（GB/s）',labelpad=3)
    ax.set_ylabel('相对各自稠密模式的加速比',labelpad=4)
    ax.legend(loc='upper left',frameon=False,ncol=2,handlelength=1.6,columnspacing=1)
    ax.text(17,1.89,'1.851×',color=COL['ours'],fontsize=7)
    ax.set_title('(a) BG50：带宽与排出并行度',loc='left',fontweight='bold',pad=5)
    ax2=fig.add_axes([.585,.23,.40,.64]);tidy(ax2)
    selected=[next(x for x in r64 if int(x['gbps'])==16 and x['mode']==m) for m in ['dense','skip']]
    components=[('compute_cycles','计算',COL['ours']),('drain_cycles','排出',COL['purple']),('load_only_cycles','未隐藏装载',COL['baseline'])]
    bottoms=np.zeros(2)
    for key,label,color in components:
        vals=np.array([float(x[key])/1e6 for x in selected])
        ax2.bar([0,1],vals,bottom=bottoms,width=.53,color=color,label=label,zorder=3)
        if key=='compute_cycles':
            for i,v in enumerate(vals):ax2.text(i,v/2,f'{v:.3f}',ha='center',va='center',color='white',fontsize=8)
        if key=='drain_cycles':
            for i,v in enumerate(vals):
                ax2.text(i+.31,bottoms[i]+v/2,f'{v:.3f}',ha='left',va='center',fontsize=6.7,color=COL['purple'])
        bottoms+=vals
    for i,x in enumerate(selected):
        ax2.text(i,float(x['cycles'])/1e6+.10,f"{float(x['latency_ms']):.3f} ms",ha='center',fontsize=7.2,fontweight='bold')
    ax2.set_ylim(0,2.12);ax2.set_xlim(-.65,1.75)
    ax2.set_xticks([0,1],['稠密发射','共享跳过']);ax2.set_yticks([0,.5,1,1.5,2]);ax2.set_ylabel('周期（百万拍）',labelpad=2)
    ax2.set_title('(b) L64：16 GB/s 周期分解',loc='left',fontweight='bold',pad=5)
    fig.legend(handles=ax2.get_legend_handles_labels()[0],labels=ax2.get_legend_handles_labels()[1],
               loc='lower center',bbox_to_anchor=(.79,.01),frameon=False,ncol=3,fontsize=6.4,
               handlelength=1,columnspacing=.9)
    fig.text(.075,.025,'RTL 仿真；BG50；10 步、560 块；200 MHz',fontsize=6.7,color=COL['muted'])
    save(fig,'fig3_performance')

def fig_power():
    comp=read_csv('component_power_2tile.csv');power=read_csv('power_2tile.csv')
    names=['PE array','Weight buffer']
    vals={}
    for mode in ['dense','skip']:
        total=next(r for r in comp if r['component']=='Core dynamic total')
        pe=next(r for r in comp if r['component']=='PE array')
        w=next(r for r in comp if r['component']=='Weight buffer')
        p=np.array([float(pe[mode+'_mW']),float(w[mode+'_mW']),float(total[mode+'_mW'])-float(pe[mode+'_mW'])-float(w[mode+'_mW'])])/1000
        e=np.array([float(pe[mode+'_uJ']),float(w[mode+'_uJ']),float(total[mode+'_uJ'])-float(pe[mode+'_uJ'])-float(w[mode+'_uJ'])])
        vals[mode]={'p':p,'e':e,'percent':p/p.sum()*100}
    fig=plt.figure(figsize=(3.5,2.35))
    axp=fig.add_axes([.125,.31,.34,.52]);axe=fig.add_axes([.635,.31,.34,.52])
    colors=[COL['ours'],COL['purple'],COL['baseline']]
    for ax,key,ylim,unit,title in [(axp,'p',4.5,'动态功率（W）','(a) 活动估计'),(axe,'e',146,'动态能量（μJ）','(b) 同一任务')]:
        tidy(ax)
        bottom=np.zeros(2)
        for j,(color,label) in enumerate(zip(colors,['PE 阵列','权重缓存','其余模块'])):
            x=np.array([vals[m][key][j] for m in ['dense','skip']])
            ax.bar([0,1],x,bottom=bottom,width=.60,color=color,label=label,zorder=3)
            for k,m in enumerate(['dense','skip']):
                labeltext=f'{x[k]:.3f}' if key=='p' else f"{vals[m]['percent'][j]:.1f}%"
                ax.text(k,bottom[k]+x[k]/2,labeltext,ha='center',va='center',fontsize=5.8,
                        color='white' if j<2 else COL['dark'])
            bottom+=x
        for k,m in enumerate(['dense','skip']):
            ax.text(k,bottom[k]+ylim*.025,f'{bottom[k]:.3f}',ha='center',va='bottom',fontsize=6.4,fontweight='bold')
        ax.set_ylim(0,ylim);ax.set_xlim(-.57,1.57);ax.set_xticks([0,1],['稠密','跳过'])
        ax.tick_params(labelsize=6.3);ax.set_ylabel(unit,labelpad=2,fontsize=6.6)
        ax.set_title(title,loc='left',fontweight='bold',fontsize=7.3,pad=5)
    axp.set_yticks([0,1,2,3,4]);axe.set_yticks([0,40,80,120])
    fig.legend(handles=axp.get_legend_handles_labels()[0],labels=axp.get_legend_handles_labels()[1],
        loc='upper center',bbox_to_anchor=(.55,1.015),ncol=3,frameon=False,fontsize=6.5,
        handlelength=1,columnspacing=1)
    fig.text(.12,.17,'时长 36.885 → 22.675 μs；动态能量 −31.0%',fontsize=6.5)
    fig.text(.12,.065,'BG50 / 16 GB/s / 连续两块\nSAIF 驱动布线后估计；百分比按各模式自身总量',fontsize=6.1,color=COL['muted'],linespacing=1.5)
    save(fig,'fig4_power_energy')

def main():
    stats=fig_sparsity()
    fig_architecture();fig_packing();fig_performance();fig_power()
    (OUT/'derived_values.json').write_text(json.dumps(stats,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print('Generated five PDF/SVG figure pairs in',OUT)

if __name__=='__main__': main()
