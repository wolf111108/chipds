"""Verify a plane-per-drain soft16 core on directed operands or a Phase P replay."""
import argparse
import json
import subprocess
import tempfile
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]


def packed(values, bits):
    mask = (1 << bits) - 1
    digits = bits // 4
    return ''.join(f'{int(v) & mask:0{digits}x}' for v in reversed(values))


def directed(out, k, count):
    rng = np.random.default_rng(23)
    with (out/'act.mem').open('w') as af, (out/'weight.mem').open('w') as wf:
        for t in range(count):
            for i in range(k):
                a = rng.integers(-128, 128, 8)
                w = rng.integers(-8, 8, 256)
                if t == 0:
                    a[:] = -4
                    w[::2], w[1::2] = -8, 7
                elif t == 1:
                    a[:] = 0
                elif i % 3 == 0:
                    a[:] = -128
                print(packed(a, 8), file=af)
                print(packed(w, 4), file=wf)


def matrix(f, k, width, bits):
    rows = []
    for _ in range(k):
        line = f.readline().strip()
        if not line:
            raise ValueError("missing operand row")
        rows.append(bytes.fromhex(line.zfill(width*bits//4))[::-1])
    raw = b"".join(rows)
    data = np.frombuffer(raw, dtype=np.uint8).reshape(k, -1)
    if bits == 8:
        return data.view(np.int8).astype(np.int32)
    nibbles = np.stack((data & 15, data >> 4), axis=-1).reshape(k, width)
    return (nibbles.astype(np.int32) ^ 8) - 8


def make_reference(out, k, tiles, previous=None, lanes=64, channel_scales=False, tile_issues=None, p=8, c=256):
    if p < 1 or c < lanes or c % lanes or c % 2:
        raise ValueError("invalid array dimensions for packed W4 and drain lanes")
    skip_issues = 0
    with (out/'act.mem').open() as af, (out/'weight.mem').open() as wf, (out/'plane.mem').open('w') as gf:
        for tile in range(tiles):
            before_tile = skip_issues
            a = matrix(af, k, p, 8)
            w = matrix(wf, k, c, 4)
            magnitude = np.where(a < 0, ~a, a)
            full = np.zeros((p, c), dtype=np.int32)
            for g in range(4):
                digits = ((magnitude >> (2*g)) & 3) + ((a < 0) & (g == 0))
                digits = np.where(a < 0, -digits, digits)
                skip_issues += int(np.any(digits, axis=1).sum())
                partial = digits.T @ w
                if partial.min() < -32768 or partial.max() > 32767:
                    raise ValueError('plane overflow')
                full += partial * (4**g)
                groups = c // lanes
                for slot in range(groups):
                    columns = np.arange(slot, c, groups)
                    exponents = (columns % 9) - 4 if channel_scales else 0
                    for row in reversed(range(p)):
                        v = partial[row, columns]
                        scaled = np.ldexp(v.astype(np.float32), exponents).astype(np.float32)
                        print(v[::-1].astype('>u4').tobytes().hex(),
                              scaled.view(np.uint32)[::-1].astype('>u4').tobytes().hex(), file=gf)
            np.testing.assert_array_equal(full, a.T @ w)
            if tile_issues is not None:
                tile_issues.append(skip_issues - before_tile)
            if previous is not None:
                fp = full.astype(np.float32).view(np.uint32)
                for slot in range(8):
                    for row in reversed(range(p)):
                        for col in range(slot, c, 8):
                            fields = previous.readline().split()
                            if (len(fields) != 5 or list(map(int, fields[:3])) != [tile,row,col]
                                    or int(fields[3],16) != int(full[row,col]) & 0xffffffff
                                    or int(fields[4],16) != int(fp[row,col])):
                                raise ValueError(f'Phase P reference mismatch at {tile}/{row}/{col}')
        if previous is not None and previous.read().strip():
            raise ValueError('surplus Phase P reference outputs')
        if af.read().strip() or wf.read().strip():
            raise ValueError('surplus operand rows')
    return skip_issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sim', choices=['vcs','iverilog'], default='vcs')
    parser.add_argument('--replay', type=Path, help='verified Phase P streaming directory with sim/*.mem')
    parser.add_argument('--lanes', type=int, choices=(32,64), default=64)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='soft16-') as tmp:
        out = Path(tmp)
        if args.replay:
            summary = json.loads((args.replay/'summary.json').read_text())
            if (summary['status'],summary['schedule'],summary['p'],summary['c']) != ('PASS','streaming',8,256):
                raise ValueError('expected P8/C256 verified streaming replay')
            k, tiles = summary['shape_M_K_N'][1], summary['output_tiles']
            for name in ('act.mem','weight.mem'):
                (out/name).symlink_to((args.replay/'sim'/name).resolve())
        else:
            k, tiles = 768, 5
            directed(out,k,tiles)
        if not 1 <= k <= 768 or tiles < 1:
            raise ValueError('unsupported replay dimensions')
        skip = make_reference(out,k,tiles,lanes=args.lanes,channel_scales=True)
        if args.replay and skip != summary['totals']['skip']['issued_groups']:
            raise ValueError('sparse issue count differs from Phase P')
        files = [ROOT/p for p in (ROOT/'v2/rtl/files.f').read_text().splitlines() if p.strip()]
        files.append(Path(__file__).with_name('tb_plane.sv').resolve())
        defines = ['V2_SOFT16_PLANE','BG_PE_BEHAVIORAL',f'SOFT_K={k}',f'SOFT_LANES={args.lanes}']
        if args.sim == 'vcs':
            compile_cmd = ['vcs','-full64','-sverilog','-top','tb_plane', *['+define+'+d for d in defines]]
            run_cmd = ['./simv']
        else:
            compile_cmd = ['iverilog','-g2012','-s','tb_plane', *['-D'+d for d in defines]]
            run_cmd = ['vvp','simv']
        subprocess.run([*compile_cmd,'-o','simv',*files],cwd=out,check=True)
        for mode,count in enumerate([4*k*tiles,skip]):
            subprocess.run([*run_cmd,f'+tiles={tiles}',f'+skip={mode}',f'+issues={count}'],cwd=out,check=True)


if __name__ == '__main__':
    main()
