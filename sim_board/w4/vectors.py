"""Generate an A8 tile with exactly half of its shared BSC groups skippable."""
import argparse
import hashlib
import json
from pathlib import Path
import random
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from host.board_v1.isa import Instruction, gemm_command
from host.board_v1.reference import dense_gemm, pack_operands


def activation_tile(p, k, rng):
    # keep[g,k] applies to the compensated magnitude (including the negative LSB).
    keep = [1] * (2*k) + [0] * (2*k)
    rng.shuffle(keep)
    a = [[0] * k for _ in range(p)]
    for col in range(k):
        while True:
            for row in a:
                negative = bool(keep[col] and rng.getrandbits(1))
                bits = sum((rng.randrange(2 if g == 3 else 4) << (2*g))
                           for g in range(4) if keep[g*k+col])
                row[col] = ~bits if negative else bits
            actual = [any((((~row[col] if row[col] < 0 else row[col]) >> (2*g)) & 3)
                          or (g == 0 and row[col] < 0) for row in a) for g in range(4)]
            if actual == [keep[g*k+col] for g in range(4)]:
                break
    return a, keep


def write_hex(path, values, digits):
    path.write_text(''.join(f'{x:0{digits}x}\n' for x in values))


def words(data):
    return [int.from_bytes(data[i:i+16], 'little') for i in range(0, len(data), 16)]


def generate(out, p, c, k, seed, skip):
    out.mkdir(parents=True, exist_ok=True)
    rng = random.Random(seed)
    a, keep = activation_tile(p, k, rng)
    w = [[rng.randrange(-8, 8) for _ in range(c)] for _ in range(k)]
    bias = [rng.randrange(-64, 65) for _ in range(c)]
    exp = [-6] * c
    raw = [sum(x*y[j] for x, y in zip(row, w)) for row in a for j in range(c)]
    expected = dense_gemm(a, w, bias, exp)
    program, memory = [], bytearray()
    for img in pack_operands(a, w, bias, exp, p=p, c=c):
        program.append(Instruction.load(img.region, len(memory), img.local_address, len(img.data)//16))
        memory.extend(img.data)
    dest = len(memory)
    memory.extend(bytes([0xa5]) * (p*c))
    program += [Instruction.gemm(gemm_command(p, c, k, skip=skip), dest), Instruction(0)]
    write_hex(out/'instructions.mem', words(b''.join(i.encode() for i in program)), 32)
    write_hex(out/'memory.mem', words(memory), 32)
    write_hex(out/'golden.mem', [x & 255 for row in expected for x in row], 2)
    write_hex(out/'sums.mem', [x & 0xffffffff for x in raw], 8)
    write_hex(out/'keep.mem', keep, 1)
    config = dict(p=p, c=c, k=k, seed=seed, skip=int(skip), groups=4*k,
                  zero_groups=keep.count(0), destination=dest, words=len(memory)//16,
                  instructions=len(program), period_ns=5)
    config['sha256'] = {f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in sorted(out.glob('*.mem'))}
    (out/'vectors.json').write_text(json.dumps(config, indent=2)+'\n')
    return config


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path)
    parser.add_argument('--p', type=int, choices=(2,4,8), default=8)
    parser.add_argument('--c', type=int, choices=range(16,257,16), default=256)
    parser.add_argument('--k', type=int, choices=range(1,769), default=64, metavar='1..768')
    parser.add_argument('--seed', type=int, default=20261119)
    parser.add_argument('--dense', action='store_true')
    args = parser.parse_args()
    print(json.dumps(generate(args.out, args.p, args.c, args.k, args.seed, not args.dense), indent=2))
