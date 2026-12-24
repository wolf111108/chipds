"""Each row is committed only after checking counts and the quantized outputs."""
import json,os,sys,csv,re,subprocess,traceback
from pathlib import Path as P
from concurrent.futures import ThreadPoolExecutor,as_completed
from functools import lru_cache
from time import ctime
out=P.cwd()
old=P(os.environ['OLD'])
work=P(os.environ['WORK'])
tasks=json.loads(P('tasks.json').read_text())
ops=json.loads((old/'jobs.json').read_text())
stages=['D1','D2','D3']
bw=[0.5,1,2,4,8,12,16,24,32]
sparse=[f'bg{i}' for i in range(10,91,5)]
def require(test,msg):
    if not test:raise ValueError(msg)
def save(path,rows):
    with path.with_suffix('.tmp').open('w') as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]))
        w.writeheader();w.writerows(rows)
    path.with_suffix('.tmp').replace(path)
def invoke(path,cmd,cwd):
    cmd=[*cmd,'+vcs+lic+wait']
    (path/'cmd.txt').write_text(' '.join(map(str,cmd))+'\n')
    with (path/'vcs.log').open('w') as log:
        subprocess.run(cmd,cwd=cwd,check=True,stdout=log,stderr=subprocess.STDOUT,timeout=172800)
    s=(path/'vcs.log').read_text(errors='replace')
    require(not re.search(r'Fatal:|ERROR:|Error-\[',s),path)
    return s
@lru_cache(None)
def gold(n):
    return b''.join(bytes.fromhex(l.split()[1])[::-1] for l in (out/'data'/n/'gold.mem').read_text().splitlines())
def verify(n,path):
    data=gold(n)
    seen=set()
    soft=tasks[n]['soft']
    for i,l in enumerate(path.read_text().splitlines()):
        *pos,value=l.split()
        if soft:
            r,c,g,s=map(int,pos[:4]);mask=int(pos[4],16)
            start=(i//640*1024+c*256+64*s+g)*10+r
            got=bytes(v if mask>>j&1 else 0 for j,v in enumerate(bytes.fromhex(value)[::-1]))
        else:
            r,g=map(int,pos)
            start=(i//40*256+g)*10+r
            got=bytes.fromhex(value)[::-1]
        require(start not in seen and data[start:start+40*len(got):40]==got,(n,i,l[:45],start))
        seen.add(start)
    require(len(seen)*(16 if soft else 64)==len(data),n)
def one(kind,d,n,rate):
    j=tasks[n]
    warm=d=='D3'
    issues=j['dense' if d=='D1' else 'issues']
    tag=f'{d}_{n}_{rate}'
    path=out/kind/tag
    path.mkdir(parents=True,exist_ok=True)
    if (path/'row.json').exists():return json.loads((path/'row.json').read_text())
    if kind=='core' and n not in linked and 'PREV' in os.environ:
        prior=P(os.environ['PREV'])/'core'/tag
        if (prior/'row.json').is_file():
            r=json.loads((prior/'row.json').read_text())
            require(r['design']==d and r['gbps']==rate and r['op']==n and r['issues']==issues and
                    'V5_PASS ' in (prior/'vcs.log').read_text(),tag)
            (path/'source.txt').write_text(str(prior)+'\n')
            return r
    tmp=work/kind/tag
    tmp.mkdir(parents=True,exist_ok=True)
    sim=work/(kind+('3' if warm else '12'))/'simv'
    source=out/'data'/n
    if kind=='core':
        opts=dict(path=source,rate2=int(2*rate),skip=int(d!='D1'),warm=int(warm),issues=issues,
                  **{k:j[k] for k in ('units','k','slabs','chunks','soft')})
        log=invoke(path,[sim]+[f'+{k}={v}' for k,v in opts.items()],tmp)
        m=re.search(r'V5_PASS (\d+) (\d+) (\d+) (\d+) (\d+)',log)
        require(m,path)
        cyc,count,w,a,runs=map(int,m.groups())
        require(runs==j['soft']*40 and count==issues and w==j['wb']*64*(1 if warm else j['slabs']),tag)
        verify(n,tmp/'output.txt')
        board=cyc;ia=0
    else:
        for f in ('input','gold'):
            link=tmp/(n+'.'+f)
            if not link.exists():link.symlink_to(source/(f+'.mem'))
        desc=int(ops['Gate' if n in sparse else n]['desc'],16)
        desc &= ~((1<<130)|(1<<113)|(((1<<32)-1)<<64))
        desc |= int(d!='D1')<<113
        row=f"{n} {desc:040x} {j['wb']} {j['ab']} 0 0 {j['pb']} {issues}\n"
        for p in [tmp,path]:(p/'commands.txt').write_text(row)
        log=invoke(path,[sim]+(['+reuse'] if warm else []),tmp)
        m=re.search(r'V5_POWER_PASS\s+'+n+r'\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)',log)
        require(m and 'GROUP_PASS 1' in log and 'CALIBRATED ' in log,path)
        board,ia,count,reads,windows=map(int,m.groups())
        w=j['wb']*64*(1 if warm else j['slabs'])
        require(0<ia<board and count==issues and reads*64==w+j['ab']*64 and windows==j['pb'],tag)
        cyc=board-ia if warm else board
        a=0 if warm else j['ab']*64
        if kind=='gate':
            from batch import verify_saif,power
            from stream import collect
            collect(tmp/(n+'.events'),path,[(0,0,board)])
            p=path/'board'
            saif=tmp/(n+'.0.saif')
            verify_saif(p,saif,cyc)
            for folder in ['baseline','annotated']:(p/folder).mkdir(exist_ok=True)
            result=power(p,saif,cyc)
            require(result['confidence']=='High',tag)
            require((p/'dut.saif.gz').stat().st_size>0,tag)
            (tmp/(n+'.events')).unlink()
            saif.unlink()
    row=dict(design=d,op=n,gbps=rate,cycles=cyc,board_cycles=board,ia_fill_cycles=ia,
             issues=issues,weight_bytes=w,ia_bytes=a,ms=cyc*5e-6)
    if n in sparse:row.update(gops=2*50*1024*4096/(cyc*5))
    if kind=='gate':row.update(core_mj=result['core_mj'],dynamic_mj=result['dynamic_mj'])
    (path/'row.json').write_text(json.dumps(row,indent=2))
    return row
chains=[('Q','K','V'),('Gate','Up')]
linked={n for group in chains for n in group}
def continuous(kind,d,names,rate):
    """Keep the DUT live across commands. One bank of the next operator is
    loaded against the producer's bandwidth budget and consumed exactly once."""
    assert kind=='core'
    tag=f"{d}_{'_'.join(names)}_{rate}"
    path=out/kind/tag
    tmp=work/kind/tag
    for p in [tmp,path]:p.mkdir(parents=True,exist_ok=True)
    warm=d=='D3'
    sim=work/('core3' if warm else 'core12')/'simv'
    target='dense' if d=='D1' else 'issues'
    data=out/'data'
    require(len({(data/n/'ia.hex').read_bytes() for n in names})==1,'IA mismatch')
    commands=''.join(f"{n} {tasks[n]['units']} {tasks[n][target]} {nxt}\n"
                     for n,nxt in zip(names,(*names[1:],'-')))
    for p in [tmp,path]:(p/'chain.txt').write_text(commands)
    log=invoke(path,[sim,'+chain',f'+path={data}',f'+rate2={int(2*rate)}',f'+warm={int(warm)}',f'+skip={int(d!="D1")}'],tmp)
    transfers=re.findall(r'^HANDOFF\s+(\w+) ((?:\d+ ){7}\d+)$',log,re.M)
    stats=re.findall(r'^V5_PASS ((?:\d+ ){4}\d+)$',log,re.M)
    require(f'CHAIN_PASS {len(names)}' in log and len(transfers)==len(stats)==len(names),tag)
    result=[]
    previous=0
    bank=0
    total_w=0
    for i,n in enumerate(names):
        j=tasks[n]
        verify(n,tmp/(n+'.txt'))
        name,details=transfers[i]
        first,hit,hint,begin,fetch,ready,output,end=map(int,details.split())
        cyc,issues,w,a,runs=map(int,stats[i].split())
        expected=j['wb']*64*(1 if warm else j['slabs'])
        total_w+=expected
        require(name==n and issues==j[target] and runs==0 and first==bank,tag)
        require(hit==int(i>0) and hint==int(i+1<len(names)),tag)
        require(w==expected+(hint-hit)*131072 and a==(0 if warm else j['units']*10240),tag)
        require(cyc==end-begin+1 and (not hit or previous+1==begin) and begin<=output<=end,tag)
        require((begin<=fetch<=ready<=end) if hint else (fetch==ready==0),tag)
        result.append(dict(design=d,op=n,gbps=rate,cycles=cyc,board_cycles=cyc,ia_fill_cycles=0,
            issues=issues,weight_bytes=w,ia_bytes=a,ms=cyc*5e-6,
            hit_bytes=131072*hit,prefetch_bytes=131072*hint,first_bank=first,
            start=begin,prefetch_start=fetch,prefetch_end=ready,output_end=output,end=end,
            exposed_prefetch_cycles=max(0,ready-output)))
        bank=(first+expected//131072)%2
        previous=end
    require(sum(r['weight_bytes'] for r in result)==total_w and
            sum(r['cycles'] for r in result)==previous-result[0]['start']+1,tag)
    save(path/'handoff.csv',result)
    return result

def main(kind):
    if kind=='core':
        todo=[(d,n,r) for r in [16,8,4,32,24,12,2,1,0.5] for n in [*chains,*(x for x in ops if x not in linked)] for d in stages[:2]]
    elif kind=='mig':todo=[(d,n,'J1') for n in sparse for d in stages[:2]]
    else:todo=[(d,n,'J1') for n in ['Gate','Up','Down','PV','QK_Softmax','Q','O','K','V'] for d in stages[:2]]
    errors=[]
    rows=[]
    expected=len(todo)
    if kind=='core':expected+=3*2*len(bw)
    with ThreadPoolExecutor({'core':2,'mig':2,'gate':2}[kind]) as pool:
        futures={pool.submit(continuous if isinstance(t[1],tuple) else one,kind,*t):t for t in todo}
        for f in as_completed(futures):
            try:
                value=f.result()
                rows.extend(value if isinstance(value,list) else [value])
            except Exception:
                errors.append(futures[f]);traceback.print_exc()
            print(ctime(),kind,futures[f],len(rows),'passed of',expected,'failures',len(errors),flush=True)
    require(not errors and len(rows)==expected,errors)
    prior=out.parent/'fig7_low.gFzrFHGk'
    def d3(name):
        with (prior/name).open() as f:
            result=[r for r in csv.DictReader(f) if r['design']=='D3']
        for r in result:
            if kind=='core':
                r['gbps']=0.5 if r['gbps']=='0.5' else int(r['gbps'])
        return result
    if kind=='core':
        saved={(r['op'],r['gbps']):r for r in d3('handoff.csv')}
        for row in d3('core_block.csv'):
            rows.append(saved[(row['op'],row['gbps'])] if row['op'] in linked else row)
    elif kind=='mig':
        rows.extend(d3('mig_sparsity.csv'))
    for name,names in [('sparsity',sparse),('block',ops)]:
        subset=[r for r in rows if r['op'] in names]
        if kind=='core' and name=='block' and subset:
            details=[r for r in subset if r['op'] in linked]
            if details:save(out/'handoff.csv',sorted(details,key=lambda r:(r['gbps'],r['design'],list(ops).index(r['op']))))
            subset=[{k:r[k] for k in ['design','op','gbps','cycles','board_cycles','ia_fill_cycles','issues','weight_bytes','ia_bytes','ms']} for r in subset]
        if subset:save(out/f'{kind}_{name}.csv',sorted(subset,key=lambda r:(r['gbps'],r['op'],r['design'])))
    require(not errors,errors)
    print('COMPLETE',kind)
if __name__=='__main__':main(sys.argv[1])
