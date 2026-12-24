from measure_fig import *
order=['Q','K','V','QK_Softmax','PV','O','Gate','Up','Down']
assert set(order)==set(ops)
todo=[(d,n) for n in ['K','V','Q','O','QK_Softmax','PV','Gate','Up','Down'] for d in stages[:2]]
rows=[]
errors=[]
with ThreadPoolExecutor(3) as pool:
    jobs={pool.submit(one,'mig',d,n,'J1'):(d,n) for d,n in todo}
    for job in as_completed(jobs):
        d,n=jobs[job]
        try:
            row=job.result()
            row['source']='RTL_J1'
            rows.append(row)
            save(out/'progress.csv',rows)
            print(ctime(),d,n,len(rows),'passed of 18',row['cycles'],'cycles')
        except Exception:
            traceback.print_exc()
            errors.append((d,n))
require(not errors,errors)
for n in order:
    j=json.loads((old/n/'cycles.json').read_text())
    require(j['issues']==tasks[n]['issues'] and j['ddr_write']==0 and j['resident']==j['board']-j['ia'],n)
    rows.append(dict(design='D3',op=n,gbps='J1',cycles=j['resident'],board_cycles=j['board'],ia_fill_cycles=j['ia'],issues=j['issues'],weight_bytes=tasks[n]['wb']*64,ia_bytes=0,ms=j['resident']*5e-6,source='prior_postroute_Warm'))
summary=[]
for d in stages:
    group=[r for r in rows if r['design']==d]
    require(len(group)==9 and {r['op'] for r in group}==set(order),d)
    cyc=sum(r['cycles'] for r in group)
    for r in group:
        r['effective_gops']=tasks[r['op']]['dense']*2560/4*2*(1018/1024 if r['op'] in ('QK_Softmax','PV') else 1)/(r['cycles']*5)
    summary.append(dict(design=d,source=group[0]['source'],cycles=cyc,ms=cyc*5e-6,effective_gops=2147123200/(5*cyc)))
save(out/'operators.csv',sorted(rows,key=lambda r:(r['design'],order.index(r['op']))))
save(out/'summary.csv',summary)
print('COMPLETE',summary)
