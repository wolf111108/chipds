#!/usr/bin/env python3
"""Run in a separate build directory. Keep the shared V3 tree read-only."""
from pathlib import Path
import random
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
V = ROOT / 'v3.1'
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / 'v3/sim'))
from run_sim import golden_softmax_row, pot_requant

# K per chunk, chunks, groups, reuse, softmax, skip
CASES = [(32, 2, 3, 3, 0, 1), (32, 1, 1, 3, 1, 1),
         (256, 1, 1, 2, 1, 1), (719, 1, 1, 2, 0, 0),
         (16, 1, 1, 1, 0, 1), (48, 3, 1, 2, 0, 1)]


def generate(work):
    rng = random.Random(20261213)
    with (work/'jobs.txt').open('w') as jobs, (work/'input.mem').open('w') as src, (work/'gold.mem').open('w') as gold:
        for k, chunks, groups, reuse, qk, skip in CASES:
            print(k, chunks, groups, reuse, qk, skip, file=jobs)
            cols = 1024 if qk else 256
            wbuf, abuf = bytearray(), bytearray()
            for group in range(groups):
                n = k*chunks
                weights = [[rng.randrange(-8, 8) for _ in range(n)] for _ in range(cols)]
                for ct in range(cols//256):
                    for t in range(n):
                        for j in range(ct*256, (ct+1)*256, 2):
                            wbuf.append((weights[j][t]&15) | ((weights[j+1][t]&15)<<4))
                for tile in range(reuse):
                    act = [[rng.randrange(-32, 32) if t%13 else 0 for t in range(n)] for _ in range(10)]
                    for chunk in range(chunks):
                        for t in range((k+15)//16*16):
                            abuf.extend(row[chunk*k+t]&255 if t<k else 0 for row in act)
                    abuf.extend(bytes(-len(abuf)%64))
                    for row in act:
                        y = [pot_requant(sum(a*b for a,b in zip(row,w)), 6) for w in weights]
                        if qk:
                            y = golden_softmax_row(y, 1018)
                        gold.write(''.join(f'{v&255:02x}\n' for v in y))
            for buf in (wbuf,abuf):
                for i in range(0,len(buf),64):
                    print(buf[i:i+64][::-1].hex(),file=src)


if __name__ == '__main__':
    work = Path(sys.argv[1]).resolve()
    work.mkdir(exist_ok=True,parents=True)
    generate(work)
    files = [ROOT/'v2/rtl'/f for f in ('mm_tile_ram.sv','v2_pe_dsp.sv','v2_pe_acc.sv','v2_drain_enable_ff.sv')]
    subprocess.run(['bash',V/'impl/prepare_core.sh',work/'core_rtl'],check=True)
    for d in [work/'core_rtl',V/'rtl',V/'sim']:
        files.extend(sorted(d.glob('*.sv')))
    args = ['vcs','-full64','-sverilog','-timescale=1ns/1ps','-top','tb_system',
            '+define+BG_PE_BEHAVIORAL','+define+V2_SOFT16_PLANE',
            '+define+V2_ACC_SNAPSHOT','+define+V2_ROW_ZERO_GATE','-l','compile.log']
    subprocess.run(args + files, cwd=work,check=True)
    subprocess.run(['./simv','-l','run.log'],cwd=work,check=True)
    if 'V31_PASS' not in (work/'run.log').read_text():
        raise RuntimeError('Missing pass marker')
