"""Build the J1 DDR image, independent INT32 golden outputs and plane checks."""
from pathlib import Path
import csv
import hashlib
import json
import os
import runpy
import numpy as np

root = Path(os.environ["ROOT"])
ref = root / "outputs/v4_pi05_bw16_20261213_013337_AgyG"
vectors = root / "outputs/2026-12-09_pi05_bw4-bw8-saif-power-10x256/kv_int4_vectors"
softmax = runpy.run_path(str(root / "v3/sim/run_sim.py"))["golden_softmax_row"]
hashes = {Path(p).parts[-3:]: h for h, p in
          (line.split() for line in (ref/"inputs.sha256").read_text().splitlines())}
jobs = {}


def raw(path):
    src = path.read_bytes()
    assert hashlib.sha256(src).hexdigest() == hashes[path.parts[-3:]], path
    return b''.join(bytes.fromhex(row.split()[0].decode())[::-1] for row in src.splitlines())


def pack(data, path):
    assert len(data) % 64 == 0
    with path.open('w') as f:
        for j in range(0, len(data), 64):
            print(data[j:j+64][::-1].hex(), file=f)


def build(name, op, k, groups, reuse, w, a, record=None, plane=None):
    dest = Path(name)
    dest.mkdir(exist_ok=True)
    qk = op == 'qk'
    nc = 4 if qk else 1
    n = groups * reuse
    ia = np.frombuffer(a, np.int8).reshape(n, k, 10)
    b = np.frombuffer(w, np.uint8)
    codes = np.stack((b & 15, b >> 4), axis=1).astype(np.int32)
    weights = ((codes ^ 8) - 8).reshape(groups, nc, k, 256)
    pad = bytes(-k*10 % 160) + bytes(-((k+15)//16*160) % 64)
    padded = b''.join(x.tobytes()+pad for x in ia)
    if plane is not None:
        expected = np.frombuffer(plane, '<i4').reshape(nc, n, 4, 4, 10, 64)
    gold = bytearray()
    issues, low, high = 0, 2047, -2048
    for idx, x in enumerate(ia.astype(np.int32)):
        wgroup = weights[idx//reuse]
        total = np.zeros((nc, 10, 256), np.int32)
        for p in range(4):
            mag = np.where(x < 0, ~x, x)
            digit = ((mag >> (2*p)) & 3) + ((x < 0) & (p == 0))
            issues += int(np.any(digit, axis=1).sum()) * nc
            sums = np.where(x < 0, -digit, digit).T @ wgroup
            low, high = min(low, int(sums.min())), max(high, int(sums.max()))
            if plane is not None:
                actual = sums[:, ::-1].reshape(nc, 10, 64, 4).transpose(0, 3, 1, 2)
                assert np.array_equal(actual, expected[:, idx, p]), (name, idx, p)
            total += sums << (2*p)
        out = np.concatenate(total, axis=1)
        assert np.array_equal(out, np.concatenate(x.T @ wgroup, axis=1))
        out = np.clip((out+32) >> 6, -128, 127).astype(np.int8)
        if qk:
            out = np.array([softmax(row.tolist(), 1018) for row in out], np.int8)
            out = out.reshape(10, 4, 64, 4).transpose(0, 1, 3, 2)
        else:
            out = out[::-1].reshape(10, 64, 4).transpose(2, 0, 1)
        gold.extend(out.tobytes())
    assert -2048 <= low <= high <= 2047, (name, low, high)
    if record:
        assert [issues, low, high] == [int(record[key]) for key in ('issues','plane_min','plane_max')]
    else:
        assert bytes(gold) == bytes([1])*2560
    pack(w+padded, dest/'input.mem')
    pack(gold, dest/'gold.mem')
    desc = (0x100000 | (0x500000 << 32) | (0x700000 << 64) | (k << 96) |
            (1 << 106) | (6 << 111) | (groups << 116) | (reuse << 124) |
            (1018 << 132) | (int(qk) << 143) | (1 << 144))
    wb, ab, yb = len(w)//64, len(padded)//64, len(gold)//64
    assert wb == 2*k*nc*groups and ab == n*((160*((k+15)//16)+63)//64)
    assert yb == 40*n*nc and wb+ab <= 100000 and yb <= 8192
    args = f"+desc={desc:040x} +wb={wb} +ab={ab} +yb={yb} +issues={issues}"
    (dest/'args').write_text(args+'\n')
    jobs[name] = dict(operator=op, k=k, groups=groups, reuse=reuse, issues=issues,
                      wb=wb, ab=ab, yb=yb, plane_min=low, plane_max=high,
                      plane_values=nc*n*4*10*256, descriptor=f'{desc:040x}',
                      input_sha256=hashlib.sha256(w+padded).hexdigest(),
                      gold_sha256=hashlib.sha256(gold).hexdigest())
    print(name, wb+ab, yb, low, high, flush=True)


build("smoke", "smoke", 16, 1, 1, bytes([0x11])*2048, bytes([4])*160)
for row in csv.DictReader((ref/"rtl_groups.csv").open()):
    if row['design'] != "D3":
        continue
    op = row['operator']
    k, tiles, reuse = (int(row[x]) for x in ('k','tiles','reuse'))
    n = tiles//4 if op == "qk" else tiles
    src = vectors/op/f'k{k}'
    a = raw(src/'act.mem')
    assert a == a[:n*k*10]*(tiles//n)
    build(op+str(k), op, k, n//reuse, reuse, raw(src/'resident_w.mem'),
          a[:n*k*10], row, raw(src/'plane.mem'))
real = list(jobs.values())[1:]
assert len(real) == 11 and sum(r['wb']+r['ab'] for r in real) == 200052
assert sum(r['yb'] for r in real) == 33600 and sum(r['plane_values'] for r in real) == 8601600
Path('jobs.json').write_text(json.dumps(jobs, indent=2)+'\n')

