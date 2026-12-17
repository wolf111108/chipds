"""Full job mixed-level power runs. Launch in a dedicated build directory."""
import csv
import gzip
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
import traceback
from collections import defaultdict, Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from threading import Semaphore

base = Path.cwd()
src = Path(os.environ["SRC"])
dcp = Path(os.environ["D"])/"routed.dcp"
power_slots = Semaphore(2)
fields = {
    "dynamic": "Dynamic (W)", "static": "Device Static (W)", "total": "Total On-Chip Power (W)",
    "system": "system_i", "core": "core", "reader": "reader", "reorder": "reorder",
    "memory": "memory", "pe": "u_pe_array", "frontend": "u_frontend",
    "psum": "u_psum_accum_requant", "softmax": "u_int8_out_buf_softmax", "drain": "u_row_drain",
}


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def execute(cmd, directory, filename, limit):
    print(time.ctime(), directory.name, filename, flush=True)
    with (directory/filename).open('w') as log:
        print(*cmd, file=log, flush=True)
        subprocess.run(cmd, cwd=directory, stdout=log, stderr=subprocess.STDOUT,
                       check=True, timeout=limit)
    return (directory/filename).read_text(errors='replace')


def audit(activity, dest):
    # Report the provenance codes as well as S (simulation) fractions. The
    # denominator here is reported hierarchical nets, not Design Nets Matched.
    counts = defaultdict(Counter)
    with activity.open(errors='replace') as inp, gzip.open(dest/'activity.rpt.gz','wt',compresslevel=1) as gz:
        for line in inp:
            gz.write(line)
            name, sep, detail = line.partition(':  static probability')
            if not sep:
                continue
            codes = re.findall(r'\(([^)]+)\)', detail)
            if not codes:
                continue
            group = next((x for x in ('system_i/core','system_i/reader','system_i/reorder','memory','system_i','command')
                          if name.startswith(x+'/')), 'other')
            for key in [group] + (['phy'] if group=='memory' and 'ddr_phy' in name else []) + (
                    ['ddr_io'] if name.startswith('ddr3_') else []):
                counts[key][codes[-1]] += 1
    data = {}
    for key, c in counts.items():
        n = sum(c.values())
        data[key] = dict(reported=n, sources=dict(c), simulation_pct=100*c['S']/n)
    (dest/'coverage.json').write_text(json.dumps(data, indent=2)+'\n')
    return data


def get_power(directory, activity):
    report = (directory/'power.rpt').read_text()
    m = re.search(r'Design Nets Matched\s*\|\s*[\d.]+%\s*\(([\d,]+)/([\d,]+)\)',report)
    check(m, 'No SAIF matching report')
    matched, nets = (int(x.replace(',','')) for x in m.groups())
    check(0 < matched <= nets, 'Empty annotation')
    data = dict(matched=matched, nets=nets, match_pct=100*matched/nets,
                confidence=re.search(r'Confidence Level\s*\|\s*(\w+)',report)[1])
    for key, label in fields.items():
        cell = re.search(r'(?m)^\s*\|\s*'+re.escape(label)+r'\s*\|\s*([0-9.]+)\s*\|', report)
        check(cell, 'Missing power field '+label)
        data[key+'_w'] = float(cell[1])
    cov = audit(activity, directory)
    for key, label in [('core','system_i/core'),('reader','system_i/reader'),('reorder','system_i/reorder'),
                       ('memory','memory'),('phy','phy'),('ddr_io','ddr_io')]:
        data[key+'_sim_pct'] = cov.get(label,{}).get('simulation_pct')
    check(all(data[k+'_sim_pct'] for k in ['core','reader','reorder','memory']),
          'Missing simulation activity for a primary hierarchy, inspect coverage.json')
    return data


def measure(name, job):
    directory = base/name
    scratch = Path(tempfile.mkdtemp(prefix='v41_'+name+'_', dir='/dev/shm'))
    saif = scratch/'dut.saif'
    (directory/'scratch.txt').write_text(str(scratch)+'\n')
    check(shutil.disk_usage(scratch).free > 2*1024**3, "Low tmpfs space")
    cmd = [base/'simv', *(directory/'args').read_text().split(), '+saif='+str(saif)]
    log = execute(cmd, directory, 'vcs.log', 86400)
    m = re.search(r'^V41_MIX_PASS (\d+) (\d+) (\d+) (\d+)',log,re.M)
    check(m and 'Fatal:' not in log and 'ERROR:' not in log, 'VCS failed '+name)
    cycles, issues, reads, writes = map(int, m.groups())
    check((issues,reads,writes)==(job['issues'],job['wb']+job['ab'],job['yb']), 'Bad replay '+name)
    with (directory/'axi_windows.csv').open() as f:
        windows=list(csv.DictReader(f))
    check([sum(int(w[k]) for w in windows) for k in ('cycles','read_beats','write_beats')]
          == [cycles,reads,writes], 'AXI window count mismatch')
    with saif.open() as f:
        header=f.read(2048)
    (directory/'saif_header.txt').write_text(header)
    duration=float(re.search(r'\(DURATION\s+([\d.]+)',header)[1])
    check(re.search(r'TIMESCALE\s+1\s+ns',header) and abs(duration-5*cycles)<0.01,
          'SAIF timescale or duration mismatch')
    row = dict(job=name,operator=job['operator'],k=job['k'],cycles=cycles,latency_ms=cycles*5e-6,
               issues=issues,reads=reads,writes=writes,saif_bytes=saif.stat().st_size,
               warnings=log.count('WARNING:'),task_warnings=log.partition('BEGIN ')[2].partition('END ')[0].count('WARNING:'))
    (directory/'cycles.json').write_text(json.dumps(row, indent=2)+'\n')
    with power_slots:
        log=execute(['vivado','-mode','batch','-source',src/'power.tcl','-tclargs',dcp,saif],
                    directory, 'power.log', 7200)
        check('V41_POWER_COMPLETE' in log, 'Power failed '+name)
        row.update(get_power(directory, scratch/'activity.rpt'))
    row['core_target_met']=min(row[k+'_sim_pct'] for k in ('core','reader','reorder'))>=99
    row['x_warnings']=log.count('[Power 33-288]')
    for key in fields:
        row[key+'_mj']=row[key+'_w']*row['latency_ms']
    (directory/'result.json').write_text(json.dumps(row,indent=2)+'\n')
    print(time.ctime(), 'PASS', name, cycles, row['dynamic_w'],row['core_sim_pct'],row['memory_sim_pct'],flush=True)
    # Only delete temporary files created by this job, after saving all reports.
    saif.unlink()
    (scratch/'activity.rpt').unlink()
    scratch.rmdir()
    return row


def write_csv(filename, rows):
    tmp=Path(filename+'.tmp')
    with tmp.open('w',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    tmp.replace(filename)


def aggregate(label, rows):
    c=sum(r['cycles'] for r in rows)
    total=dict(operator=label,cycles=c,latency_ms=c*5e-6,
               read_beats=sum(r['reads'] for r in rows),write_beats=sum(r['writes'] for r in rows))
    for key in fields:
        val=sum(r[key+'_mj'] for r in rows)
        total[key+'_mj']=val
        total[key+'_w']=val/total['latency_ms']
    for key in ('core','reader','reorder','memory','phy','ddr_io'):
        vals=[r[key+'_sim_pct'] for r in rows]
        total['min_'+key+'_sim_pct']=min(vals) if None not in vals else None
    total['core_target_met']=all(r['core_target_met'] for r in rows)
    total['task_warnings']=sum(r['task_warnings'] for r in rows)
    return total


def main():
    jobs=json.loads(Path('jobs.json').read_text())
    Path('stage.txt').write_text('smoke\n')
    measure('smoke',jobs.pop('smoke'))
    Path('stage.txt').write_text('block9\n')
    rows, failed = {}, []
    # Start slow cases early. Collect independent diagnostics even if a job fails.
    with ThreadPoolExecutor(max_workers=4) as pool:
        tasks={pool.submit(measure,name,jobs[name]):name
               for name in sorted(jobs,key=lambda k:-jobs[k]['issues'])}
        for task in as_completed(tasks):
            try:
                rows[tasks[task]]=task.result()
            except Exception:
                failed.append(tasks[task])
                traceback.print_exc()
            if rows:
                write_csv('metrics.csv',[rows[k] for k in jobs if k in rows])
    check(not failed and len(rows)==11, 'Incomplete jobs '+str(failed))
    groups=defaultdict(list)
    for name in jobs:
        groups[rows[name]['operator']].append(rows[name])
    write_csv('operator_energy.csv',[aggregate(k,g) for k,g in groups.items()])
    block=aggregate('Block9',list(rows.values()))
    check((block['read_beats'],block['write_beats'])==(200052,33600),'Incorrect block total')
    block['effective_dense_gops']=2*1073561600/(block['cycles']*5)
    block['method']='mixed gate + MIG RTL SAIF, post-route estimate, inspect coverage and validation'
    Path('block_summary.json').write_text(json.dumps(block,indent=2)+'\n')
    print(json.dumps(block,indent=2),flush=True)
    Path('stage.txt').write_text('mixed_complete_review_coverage\n')


if __name__=='__main__':
    main()
