"""V4.1 FAST diagnostic, per-job command and write-completion windows."""
import os, time, shutil, sys, subprocess, tempfile, traceback, re, csv, gzip, json
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor, as_completed
from threading import Semaphore
from collections import defaultdict
import measure
from measure import check, write_csv
from ddr_compare import read_ports, close
from ddr_io import PADS

ROOT=Path.cwd()
SRC=Path(os.environ['SRC'])
WORK=Path(os.environ['WORK'])
POWER=Semaphore(2)
WATTS=['dynamic','core','reader','reorder','system','memory','phy','io','frontend','pe','drain','psum','softmax']
PILOT='qkv_proj256'

def stage(path,name):
    print(time.strftime('%F %T'),path.name,name,flush=True)
    (path/'stage.txt').write_text(name+'\n')

def dump(p,data):
    p.with_suffix('.tmp').write_text(json.dumps(data,indent=2)+'\n')
    p.with_suffix('.tmp').replace(p)

def simulate(dest,job,work):
    for f in ['input.mem','gold.mem']:
        (work/f).symlink_to(dest/f)
    os.mkfifo(work/'ddr.events')
    flags=(dest/'args').read_text().split()
    cmd=[str(WORK/'simv'), *flags,'+saif=job.saif','+tail=tail.saif']
    (dest/'command.txt').write_text(' '.join(cmd)+'\n')
    with (dest/'stream.log').open('w') as stats, (dest/'vcs.log').open('w') as vcs:
        proc=subprocess.Popen([sys.executable,'-u',SRC/'stream.py',work/'ddr.events'],cwd=dest,stdout=stats,stderr=subprocess.STDOUT)
        try:
            subprocess.run(cmd,cwd=work,stdout=vcs,stderr=subprocess.STDOUT,check=True,timeout=86400)
            check(proc.wait(timeout=60)==0,'DDR stream error')
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=10)
    log=(dest/'vcs.log').read_text(errors='replace')
    match=re.search(r'^V41_MIX_PASS (\d+) (\d+) (\d+) (\d+)',log,re.M)
    tail=re.search(r'^DDR_TAIL cycles=(\d+) commits_per_chip=(\d+)',log,re.M)
    check(match and tail and 'CALIBRATED ' in log and not re.search(r'Fatal:|ERROR:|Error-\[',log),'VCS checks')
    cycles,issues,rd,wr=map(int,match.groups())
    extra,commits=map(int,tail.groups())
    check(cycles>0 and (issues,rd,wr,commits)==(job['issues'],job['wb']+job['ab'],job['yb'],job['yb']),'job counts')
    shutil.copyfile(work/'axi_windows.csv',dest/'axi_windows.csv')
    with (dest/'axi_windows.csv').open() as f:
        windows=list(csv.DictReader(f))
    check([sum(int(w[k]) for w in windows) for k in ['cycles','read_beats','write_beats']]==[cycles,rd,wr],'AXI windows')
    info=dict(job=dest.name,operator=job['operator'],k=job['k'],tiles=job['plane_values']//10240,
         issues=issues,reads=rd,writes=wr,job_cycles=cycles,tail_cycles=extra,cycles=cycles+extra)
    dump(dest/'cycles.json',info)
    return info

def verify_saif(p,saif,cycles):
    checks=json.loads((p/'ddr_check.json').read_text())
    check(not checks['problems'] and checks['dqs_noncomplementary']==0,'X, conflict or unequal DQS')
    check(checks['duration_100fs'][p.name]==cycles*50000,'pin duration')
    if p.name=='job':
        check(checks['known_pads']==88,'incomplete job DQ/DQS/DM activity')
    with saif.open() as f:
        h=f.read(2048)
    (p/'saif_header.txt').write_text(h)
    check('(TIMESCALE 1 ns)' in h and abs(float(re.search(r'\(DURATION\s+([\d.]+)',h)[1])-5*cycles)<0.01,'SAIF length')
    with saif.open('rb') as s,gzip.open(p/'dut.saif.gz','wb',compresslevel=1) as f:
        shutil.copyfileobj(s,f,1024**2)

def ports(p):
    old,new=[read_ports(p/d/'ports.rpt') for d in ('baseline','annotated')]
    wanted={name:(float(prob),float(rate)) for name,rate,prob in
            (line.split() for line in (p/'ddr_rates.txt').read_text().splitlines()) if not name.startswith('ddr3_dqs_n')}
    active={name for name in PADS if not name.startswith('ddr3_dqs_n')}
    check(old.keys()==new.keys() and len(old)==107 and active<=old.keys() and wanted.keys()<=active,'J1 independent ports')
    errors=[]
    rows=[]
    for name in sorted(old):
        a,b=old[name],new[name]
        expected=wanted.get(name)
        if expected and 'S' not in (a[1],a[3]):
            ok=b[1]==b[3]=='A' and close(expected[0],b[0]) and close(expected[1],b[2])
            status='applied'
        else:
            ok=(a==b)
            status='preserved'
        if not ok: errors.append(name)
        rows.append(dict(pin=name,prior_p1=a[0],prior_rate=a[2],prior_src=a[3],
            requested_p1=expected[0] if expected else '',requested_rate=expected[1] if expected else '',
            actual_p1=b[0],actual_rate=b[2],actual_src=b[3],status=status if ok else 'mismatch'))
    write_csv(str(p/'pin_audit.csv'),rows)
    check(not errors,'port mismatch '+str(errors))
    return sum(row['status']=='applied' for row in rows)

def metrics(p,activity):
    d=measure.get_power(p,activity)
    report=(p/'power.rpt').read_text()
    for key,label in [('phy','ddr_phy_top0'),('io','I/O')]:
        d[key+'_w']=float(re.search(r'(?m)^\|\s*'+label+r'\s*\|\s*([\d.]+)',report)[1])
    for k in ['static_w','total_w']: d.pop(k,None)
    dump(p/'result.json',d)
    return d

def power(p,saif,cycles):
    with POWER:
        cmd=['vivado','-mode','batch','-source',SRC/'ddr_power.tcl','-tclargs',measure.dcp,saif]
        log=measure.execute(cmd,p,'power.log',7200)
        check('DDR_POWER_COMPLETE ' in log and 'ERROR:' not in log and 'SAIF annotation done' in log,'Vivado run')
        before=metrics(p/'baseline',saif.parent/'before.rpt')
        after=metrics(p/'annotated',saif.parent/'after.rpt')
        count=ports(p)
        check(before['matched']==after['matched'] and before['nets']==after['nets'],'SAIF match changed')
        write_csv(str(p/'comparison.csv'),[dict(metric=k,baseline=before[k],annotated=after[k])
                       for k in [x+'_w' for x in WATTS]+['match_pct','confidence']])
        after.update(cycles=cycles,latency_ms=cycles*5e-6,manual_ports=count,
                     x_warning_lines=log.count('WARNING: [Power 33-288]'))
        for k in WATTS:
            after[k+'_mj']=after[k+'_w']*after['latency_ms']
        dump(p/'result.json',after)
        (p/'stage.txt').write_text('passed\n')
        return after

def total(rows):
    result={k:sum(r[k] for r in rows) for k in ['tiles','job_cycles','tail_cycles','cycles','reads','writes','issues','job_mj','tail_mj']}
    result['latency_ms']=result['cycles']*5e-6
    result['command_ms']=result['job_cycles']*5e-6
    for k in WATTS:
        result[k+'_mj']=sum(r[k+'_mj'] for r in rows)
        result[k+'_w']=result[k+'_mj']/result['latency_ms']
    check(abs(result['dynamic_mj']-result['job_mj']-result['tail_mj'])<1e-7,'energy sum')
    return result

def run(name,j):
    dest=ROOT/name
    try:
        stage(dest,'simulation')
        work=WORK/name
        work.mkdir()
        (dest/'scratch.txt').write_text(str(work)+'\n')
        info=simulate(dest,j,work)
        windows={}
        for phase in ['job','tail']:
            cycles=info[phase+'_cycles']
            if not cycles: continue
            p=dest/phase
            (p/'baseline').mkdir()
            (p/'annotated').mkdir()
            tmp=work/phase
            tmp.mkdir()
            saif=tmp/'dut.saif'
            (work/(phase+'.saif')).rename(saif)
            verify_saif(p,saif,cycles)
        for phase in ['job','tail']:
            cycles=info[phase+'_cycles']
            if not cycles: continue
            stage(dest,'power_'+phase)
            tmp=work/phase
            windows[phase]=power(dest/phase,tmp/'dut.saif',cycles)
            # Only disposable local copies made in this run. Both activity
            # reports and the input SAIF have already been archived with gzip.
            for f in ('before.rpt','after.rpt','dut.saif'):
                (tmp/f).unlink()
        for phase in ['job','tail']:
            info[phase+'_mj']=windows.get(phase,{}).get('dynamic_mj',0.)
            info[phase+'_confidence']=windows.get(phase,{}).get('confidence','n/a')
        for k in WATTS:
            info[k+'_mj']=sum(w[k+'_mj'] for w in windows.values())
        info.update(total([info]))
        for k in ('match_pct','core_sim_pct','reader_sim_pct','reorder_sim_pct','memory_sim_pct','phy_sim_pct','manual_ports'):
            info[k]=windows['job'][k]
        dump(dest/'result.json',info)
        stage(dest,'passed')
        return info
    except Exception:
        (dest/'failure.log').write_text(traceback.format_exc())
        stage(dest,'failed')
        raise

def main():
    jobs=json.loads(Path('jobs.json').read_text())
    jobs.pop('smoke')
    check(len(jobs)==11 and PILOT in jobs,'manifest')
    stage(ROOT,'pilot_qkv_proj256')
    results={PILOT:run(PILOT,jobs[PILOT])}
    write_csv('metrics.csv',list(results.values()))
    stage(ROOT,'remaining_10')
    failed=[]
    with ThreadPoolExecutor(max_workers=4) as pool:
        fs={pool.submit(run,k,jobs[k]):k for k in sorted(jobs,key=lambda k:-(jobs[k]['issues']+jobs[k]['wb'])) if k!=PILOT}
        for f in as_completed(fs):
            name=fs[f]
            try:
                results[name]=f.result()
            except Exception:
                traceback.print_exc()
                failed.append(name)
            write_csv('metrics.csv',[results[k] for k in jobs if k in results])
            dump(Path('progress.json'),dict(passed=list(results),failed=failed))
    check(len(results)==11 and not failed,'incomplete '+str(failed))
    rows=[results[k] for k in jobs]
    op=defaultdict(list)
    for row in rows: op[row['operator']].append(row)
    summary=total(rows)
    check((len(op),summary['tiles'],summary['reads'],summary['writes'])==(6,840,200052,33600),'Block totals')
    summary.update(effective_dense_gops=2147.1232/summary['latency_ms'],
                   effective_dense_gops_per_w=2147.1232/summary['dynamic_mj'],
                   method='V4.1 FAST functional gate SAIF on routed DCP, DDR pad activity, 11 independent jobs with measured write tails. FPGA dynamic only, no external DRAM.')
    write_csv('operator_energy.csv',[dict(operator=k,**total(g)) for k,g in op.items()])
    dump(Path('block_summary.json'),summary)
    stage(ROOT,'complete')

if __name__=='__main__':
    main()
