import csv,json,os,subprocess,traceback,re
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from batch import ROOT,WORK,stage,dump,check,verify_saif,power,write_csv,WATTS
from stream import collect
jobs=json.loads(Path('jobs.json').read_text())
groups=[['Gate','Up'],['Q','K','V'],['PV'],['Down'],['QK_Softmax'],['O']]
phases=['resident','board']
def simulate(names):
    w=WORK/names[0]; w.mkdir()
    g=ROOT/'groups'/names[0];g.mkdir(parents=True)
    stage(g,'simulate')
    with (g/'commands.txt').open('w') as out:
        for n in names:
            dest=ROOT/n
            for f in ['input','gold']:
                (w/(n+'.'+f)).symlink_to(dest/(f+'.mem'))
            (dest/'vcs.log').symlink_to(g/'vcs.log')
            print(n,*(jobs[n][k] for k in 'desc wb ab hb hit pb issues'.split()),file=out)
    (w/'commands.txt').symlink_to(g/'commands.txt')
    with (g/'vcs.log').open('w') as log:
        subprocess.run([WORK/'simv'],cwd=w,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=172800)
    log=(g/'vcs.log').read_text(errors='replace')
    check('CALIBRATED ' in log and f'GROUP_PASS {len(names)}' in log and not re.search(r'Fatal:|ERROR:|Error-\[',log),'VCS '+str(names))
    rows=(w/'segments.txt').read_text()
    (g/'segments.txt').write_text(rows)
    for n in names:
        job=jobs[n]
        match=re.search(r'^V5_POWER_PASS\s+'+n+r'\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)',log,re.M)
        check(match,'missing '+n)
        c,a,i,r,b=map(int,match.groups())
        check((i,r,b)==(job['issues'],job['expected'],job['pb']) and c>a>0,n)
        dest=ROOT/n
        lines=[row for row in rows.splitlines() if row.split()[0]==n]
        (dest/'segments.txt').write_text('\n'.join(lines)+'\n')
        segs=[tuple(map(int,row.split()[2:])) for row in lines]
        check(len(segs)==2*job['slabs']+1 and segs[-1][-1]==c and sum(e-s for ia,s,e in segs if ia)==a,'segments '+n)
        dump(dest/'cycles.json',dict(op=n,board=c,resident=c-a,ia=a,issues=i,reads=r,windows=b,ddr_write=0))
    stage(g,'verified')
    return w
def analyze(w,n):
    dest=ROOT/n
    stage(dest,'merge')
    cyc=json.loads((dest/'cycles.json').read_text())
    segs=[tuple(map(int,row.split()[2:])) for row in (dest/'segments.txt').read_text().splitlines()]
    for phase in phases:(w/n/phase).mkdir(parents=True,exist_ok=True)
    with (dest/'merge.log').open('w') as log:
        subprocess.run([ROOT/'merge',n],cwd=w,stdout=log,stderr=subprocess.STDOUT,check=True)
    stage(dest,'DDR')
    collect(w/(n+'.events'),dest,segs)
    for phase in phases:
        p=dest/phase
        stage(dest,phase)
        saif=w/n/phase/'dut.saif'
        verify_saif(p,saif,cyc[phase])
        for sub in ['baseline','annotated']:(p/sub).mkdir(exist_ok=True)
        power(p,saif,cyc[phase])
    stage(dest,'passed')
def main():
    failures=[]
    stage(ROOT,'simulation')
    with ThreadPoolExecutor(4) as sims,ThreadPoolExecutor(3) as analyses:
        def group(names):
            try:w=simulate(names)
            except Exception:
                traceback.print_exc()
                failures.append(names)
                return []
            return [analyses.submit(analyze,w,n) for n in names]
        tasks=list(sims.map(group,groups))
        for task in sum(tasks,[]):
            try:task.result()
            except Exception:
                traceback.print_exc()
                failures.append(str(task))
    check(not failures,str(failures))
    for phase in phases:
        rows=[dict(op=n,**json.loads((ROOT/n/phase/'result.json').read_text())) for n in jobs]
        write_csv(phase+'.csv',rows)
        t=sum(r['cycles'] for r in rows)
        summary=dict(cycles=t,latency_ms=t*5e-6,all_high=all(r['confidence']=='High' for r in rows),
                     min_match_pct=min(r['match_pct'] for r in rows),
                     min_core_sim_pct=min(r['core_sim_pct'] for r in rows))
        for k in WATTS:
            energy=sum(r[k+'_mj'] for r in rows)
            summary[k+'_mj']=energy
            summary[k+'_w']=energy/summary['latency_ms']
        dump(ROOT/(phase+'.json'),summary)
        print(phase,summary)
    stage(ROOT,'complete')
if __name__=='__main__':main()
