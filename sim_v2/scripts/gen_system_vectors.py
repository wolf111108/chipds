#!/usr/bin/env python3
"""Portable full-core fixtures from independent dense integer and PoT oracles.

No RTL implementation state is used. Every fixture records its seed/profile.
Only addressed image words are loaded, including complete returned RAM lanes.
"""
from pathlib import Path
import hashlib
import json
import random
from sim_v2.models import Command, Profile, QParam, ReferenceModel


def generate(destination, seed=1, p=2, c=16):
    profile=Profile(p=p,c=c)
    rng=random.Random(seed)
    cases=[]
    for ab in (4,6,8,10,12):
        for wb in (4,8):
            for ob in (4,8):
                for skip in (0,1):
                    cases.append((ab,wb,ob,skip,17,0,0))
    cases += [(12,8,8,1,k,0,0) for k in (1,15,16,767,768)]
    cases += [(8,4,8,1,17,pat,0) for pat in (1,2,3)]
    cases += [(8,8,8,1,17,0,abort) for abort in (1,2,3)]
    cases += [(4,4,4,1,1,0,0)]  # fresh legal job after all reset points
    lines=[];outputs=0;completed=0;cancelled=0
    for ident,(ab,wb,ob,skip,k,pattern,abort) in enumerate(cases,1):
        m=p if ident%3 else 1
        n=c if ident%2 else min(c,3)
        a=[[rng.randrange(-(1<<(ab-1)),1<<(ab-1)) for _ in range(k)] for _ in range(m)]
        for t in range(m):
            for kk in range(k):
                if pattern==1 or (pattern==2 and kk >= (k-1)//16*16):a[t][kk]=0
                if pattern==3:a[t][kk]=-1 if t==0 and kk==0 else 0
        w=[[rng.randrange(-(1<<(wb-1)),1<<(wb-1)) for _ in range(n)] for _ in range(k)]
        if wb==4:w=[[(v&15)|(rng.randrange(16)<<4) for v in row] for row in w]
        qs=[QParam(rng.randrange(-512,513),(-31,31,0,-1,-8)[j%5]) for j in range(c)]
        cmd=Command(job_id=ident,m_base=100,n_base=200,m_count=m,n_count=n,k_count=k,
                    act_bits=ab,weight_bits=wb,out_bits=ob,skip_enable=skip)
        model=ReferenceModel(profile);model.store.load_image(a,w,qs,ab,wb)
        expected=model.run(cmd)
        words=set()
        for g in range(ab//2):
            for seg in range((k+15)//16):
                first=(g*48+seg)*p*4;last=first+p*4
                words.update((0,addr//16) for addr in range(first,last))
        words.update((1,addr//16) for addr in range(((k+15)//16)*p*2))
        words.update((2,addr//16) for addr in range(k*c))
        words.update((3,addr//16) for addr in range(c*8))
        for region,address in sorted(words):
            data=int.from_bytes(model.store.memory[region][16*address:16*address+16],'little')
            payload=region|(address<<2)|(data<<18)|(0xffff<<146)
            response=region|(address<<2)
            lines.append(f'L {payload:041x} {response:07x}\n')
        lines.append(f'J {cmd.pack():032x} {expected["issued_packs"]} {expected["skipped_packs"]} {len(expected["outputs"])} {abort}\n')
        for out in expected['outputs']:
            packet=out.meta|((out.q&255)<<82)|(out.saturated<<90)
            lines.append(f'{packet:023x}\n')
        if abort:cancelled+=1
        else:completed+=1;outputs+=len(expected['outputs'])
    # External configuration rejection does not need an operand read.
    for field,value,code in [('version',2,1),('m_count',0,2),('k_count',769,2),('act_bits',5,3)]:
        cmd=Command(job_id=100+code,**{field:value})
        lines.append(f'E {cmd.pack():032x} {code}\n')
    data=''.join(lines).encode();destination=Path(destination)
    destination.parent.mkdir(parents=True,exist_ok=True);destination.write_bytes(data)
    result={'seed':seed,'P':p,'C':c,'jobs':len(cases)+4,'completed':completed+4,
            'cancelled':cancelled,'expected_completed_outputs':outputs,
            'sha256':hashlib.sha256(data).hexdigest(),'oracle':'independent dense integer GEMM + exact RNE'}
    destination.with_suffix('.json').write_text(json.dumps(result,indent=2)+'\n')
    return result
