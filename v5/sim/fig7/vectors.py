"""Build one shared A8/W4 data set for the core and complete J1 board."""
from pathlib import Path
import os,sys,json,hashlib
import numpy as np
root=Path(os.environ['ROOT'])
old=Path(os.environ['OLD'])
sys.path.insert(0,str(root/'v5/sim'))
from run import gemm,lines
def _signed_a8_from_compensated_digits(rng: np.random.Generator, zero_mask: np.ndarray) -> np.ndarray:
    """Synthesize signed INT8 activations A[M, K] whose P=10 compensated BG2 zero mask matches zero_mask[M_TILES, K, 4]."""
    a = np.zeros((M, K), dtype=np.int8)
    for mt in range(M_TILES):
        r0, r1 = mt * P, (mt + 1) * P
        # Note: in compensated two's-complement BG2, u_0 = (3 - b_0) + 1 in [1, 4] for all negative values.
        # Therefore any (mt, k) with zero_mask[mt, k, 0] == True MUST have non-negative tokens (sign = 0).
        signs = rng.integers(0, 2, size=(P, K), dtype=np.int32)
        signs[:, zero_mask[mt, :, 0]] = 0

        mag = np.zeros((P, K), dtype=np.int32)
        for g in range(4):
            active_k = np.flatnonzero(~zero_mask[mt, :, g])
            if active_k.size == 0:
                continue
            hi = 2 if g == 3 else 4
            digits = rng.integers(0, hi, size=(P, active_k.size), dtype=np.int32)
            if g == 0:
                # Negative values require u_0 >= 1 so two's-complement compensation reproduces (u_0, u_1, u_2, u_3) exactly.
                neg = signs[:, active_k] == 1
                digits = np.where(neg, rng.integers(1, 4, size=(P, active_k.size), dtype=np.int32), digits)
            all_zero = np.all(digits == 0, axis=0)
            if np.any(all_zero):
                bad = np.flatnonzero(all_zero)
                pick_row = rng.integers(0, P, size=bad.size)
                digits[pick_row, bad] = rng.integers(1, hi, size=bad.size, dtype=np.int32)
            mag[:, active_k] += digits << (2 * g)
        vals = np.where(signs == 1, -mag, mag)
        a[r0:r1, :] = vals.astype(np.int8)
    return a

M,K,N,P,M_TILES=50,1024,4096,10,5
rng=np.random.default_rng(20261207)
w=rng.integers(-8,8,size=(K,N),dtype=np.int8)
perm=rng.permutation(20480)
ww=w.reshape(K,16,256).transpose(1,0,2).astype(np.int32)
packed=((ww[:,:,::2]&15)|((ww[:,:,1::2]&15)<<4)).astype('u1').tobytes()
def pack64(seq):
    return b''.join(bytes.fromhex(x)[::-1] for x in seq)
tasks={}
def add(n,a,b,gold,issues,slabs,chunks,soft):
    d=Path('data')/n
    d.mkdir(parents=True)
    with (d/'w.hex').open('w') as f:lines(f,b,128)
    with (d/'ia.hex').open('w') as f:lines(f,a,160)
    with (d/'input.mem').open('w') as f:lines(f,b+a,64)
    (d/'gold.mem').write_text(gold)
    units=len(b)//131072*slabs
    assert len(a)==slabs*chunks*(256 if soft else 1024)*10
    assert len(gold.splitlines())==(units//chunks)*(64 if soft else 16)
    tasks[n]=dict(units=units,k=256 if soft else 1024,slabs=slabs,chunks=chunks,soft=int(soft),
        issues=issues,dense=units*4096,wb=len(b)//64,ab=len(a)//64,pb=len(gold.splitlines()),
        sha256=hashlib.sha256(b+a).hexdigest())
for n,j in json.loads((old/'jobs.json').read_text()).items():
    data=(old/n/'input.mem').read_text().splitlines()
    i=j['wb']
    add(n,pack64(data[i:i+j['ab']]),pack64(data[:i]),(old/n/'gold.mem').read_text(),
        j['issues'],40 if n in ('QK_Softmax','PV') else 5,dict(Down=4,O=2).get(n,1),n=='QK_Softmax')
assert sum(j['issues'] for j in tasks.values())==811490
assert sum(j['dense'] for j in tasks.values())==1679360
for pct in range(10,91,5):
    mask=np.zeros(20480,dtype=bool)
    mask[perm[:20480*pct//100]]=True
    x=_signed_a8_from_compensated_digits(np.random.default_rng(20261207+pct),mask.reshape(5,K,4))
    a=x.reshape(5,10,K).transpose(0,2,1)
    mag=np.where(a<0,~a,a)
    actual=np.stack([(((mag>>(2*g))&3)+((a<0) if g==0 else 0)==0).all(2) for g in range(4)],-1)
    assert np.array_equal(mask,actual.ravel())
    y,over=gemm(x.astype(np.int32),w.astype(np.int32),6)
    output=[]
    for col in range(16):
        for m in range(5):
            data=y[m*10:m*10+10,col*256:col*256+256].T.astype('i1').tobytes()
            for i in range(16):
                output.append(f'{320+m*256+col*16+i} {data[i*160:i*160+160][::-1].hex()}\n')
    add(f'bg{pct}',a.tobytes(),packed,''.join(output),int((~mask).sum())*16,5,1,False)
    print(pct,over,flush=True)
Path('tasks.json').write_text(json.dumps(tasks,indent=2))
