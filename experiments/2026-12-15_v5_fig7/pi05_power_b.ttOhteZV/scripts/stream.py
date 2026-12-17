"""Consume settled 4-state VCS events as they arrive. No unbounded trace files."""
from pathlib import Path
import sys, csv, json, re
from collections import Counter
from ddr_io import check, PADS, events, classify
FIELDS='t0 t1 tx tz read write idle read0 read1 write0 write1 read_tc write_tc tri_tc conflict unknown_oe invalid_drive undriven'.split()

def collect(path,dest,segments):
    totals={k:[Counter() for pin in PADS] for k in ('board','resident')}
    counts={k:Counter() for k in totals}
    index=-1
    stats = [Counter() for pin in PADS]
    phase, last, prev, invalid, samples = None, None, None, 0, 0
    allowed={('0','1'),('1','0'),('z','z')}
    for t, marks, values in events(path):
        if last is not None:
            dt=t-last_t
            samples+=1
            for a,b in zip(last[64:72],last[72:80]):
                if (a[0],b[0]) not in allowed or a[1:]!=b[1:]:
                    invalid+=1
            for i,(s,v) in enumerate(zip(stats,last)):
                value,tri,rd=v
                mode=classify(*v)
                s[mode]+=dt
                s['t'+value]+=dt
                if mode in ('read','write'):
                    if value in '01':
                        s[mode+value]+=dt
                        if prev and prev[i][1:]==v[1:] and prev[i][0] in '01' and prev[i][0]!=value:
                            s[mode+'_tc']+=1
                    else:
                        s['invalid_drive']+=dt
                if prev and tri in '01' and prev[i][1] in '01' and prev[i][1]!=tri:
                    s['tri_tc']+=1
            prev=last
        if marks:
            if index<0:
                check(marks=='b','start')
                start=t
            else:
                ia,b,e=segments[index]
                check(t-start==50000*e and last_t<t,'time')
                for key in totals:
                    if key=='resident' and ia:continue
                    counts[key].update(duration=50000*(e-b),bad=invalid,samples=samples)
                    for dst,src in zip(totals[key],stats):dst.update(src)
                check(marks==('f' if index+1==len(segments) else 'r' if ia else 'a'),marks)
            index+=1
            stats=[Counter() for pin in PADS]
            prev=None
            invalid=samples=0
        last_t,last=t,values
    check(index==len(segments) and marks=='f','incomplete DDR stream')
    for key,c in counts.items():
        save(dest,key,c['duration'],totals[key],c['bad'],c['samples'])

def save(root,phase,duration,stats,bad,samples):
    dest=root/phase
    dest.mkdir(exist_ok=True)
    problems=[]
    rates=[]
    with (dest/'ddr_activity.csv').open('w', newline='') as f:
        w=csv.writer(f)
        w.writerow(['phase','pin','duration_100fs',*(k if k.endswith('_tc') else k+'_100fs' for k in FIELDS),'signal_rate_mtrs','p1_driven'])
        for pin,s in zip(PADS,stats):
            check(sum(s['t'+v] for v in '01xz')==duration and duration>0,pin)
            known=s['t1']+s['t0']
            p=s['t1']/known if known else None
            rate=(s['read_tc']+s['write_tc'])*1e7/duration
            w.writerow([phase,pin,duration,*(s[k] for k in FIELDS),rate,p])
            if any(s[k] for k in ('write','conflict','unknown_oe','invalid_drive','undriven','tx')):
                problems.append([pin,dict(s)])
            # An undriven pad has no measured binary probability. Preserve
            # the native activity for that pad and the separate enable.
            if known:
                rates.append(f'{pin} {rate:.10g} {p:.10g}\n')
    (dest/'ddr_rates.txt').write_text(''.join(rates))
    data=dict(duration_100fs={phase:duration},dqs_noncomplementary=bad,intervals=samples,
              problems=problems,known_pads=len(rates))
    (dest/'ddr_check.json').write_text(json.dumps(data,indent=2)+'\n')
    print(phase,duration,samples,bad,len(problems),len(rates),flush=True)

