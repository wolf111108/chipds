"""Independent integer golden, packed AXI traffic and VCS regression."""
from pathlib import Path
import argparse
import subprocess
import numpy as np

V = Path(__file__).resolve().parents[1]
ROOT = V.parent


def softmax(scores):
    # Same integer reciprocal approximation as V3, without RTL lane ordering.
    delta = scores.max(1, keepdims=True) - scores
    ex = 32768 >> np.minimum(delta, 16)
    total = ex.sum(axis=1, keepdims=True)
    msb = np.floor(np.log2(total)).astype(np.int64)
    idx = (total >> (msb - 8)) & 255
    den = 513 + 2 * idx
    reciprocal = (2130706432 + den // 2) // den
    shift = np.minimum(msb + delta, 23)
    return np.minimum(127, (reciprocal + (1 << (shift - 1))) >> shift).astype(np.int32)


def lines(f, data, width):
    assert len(data) % width == 0
    for i in range(0, len(data), width):
        print(data[i:i+width][::-1].hex(), file=f)


# name, K, N, input/output A-SRAM window, PoT shift. Softmax has a
# separate score SRAM. QK/Softmax/PV cover all eight heads with a single shared K/V.
OPS = [
    ("QK", 256, 1024, 0, 640, 2),
    ("Softmax", 1024, 1024, None, 640, 0),
    ("Q", 1024, 2048, 0, 1024, 5),
    ("K", 1024, 256, 0, 1024, 5),
    ("O", 2048, 1024, 1024, 0, 5),
    ("Gate", 1024, 4096, 0, 320, 5),
    ("Down", 4096, 1024, 320, 1728, 5),
    ("V", 1024, 256, 0, 1024, 5),
    ("Up", 1024, 4096, 0, 320, 5),
    ("PV", 1024, 256, 640, 1024, 4),
]


def gemm(x, b, sh):
    acc = np.zeros((len(x), b.shape[1]), np.int32)
    over = 0
    for i in range(0, len(b), 1024):
        u = x[:, i:i+1024]
        neg = u < 0
        mag = np.where(neg, ~u, u)
        for plane in range(4):
            digit = ((mag >> (plane*2)) & 3) + (neg if plane == 0 else 0)
            z = np.where(neg, -digit, digit) @ b[i:i+1024]
            over += np.count_nonzero((z < -2048) | (z > 2047))
            acc += (((z+2048) % 4096)-2048) << (2*plane)
    return np.clip((acc+(1 << (sh-1))) >> sh, -128, 127), over


def generate(work, full, op=None):
    cases = [(i, 5 if full else 1, 1024) for i in range(len(OPS))]
    if full:
        cases += [(0, 1, 50), (0, 5, 1018), (1, 1, 50), (1, 5, 1018)]
    if op:
        cases = [case for case in cases if OPS[case[0]][0] == op]
    with (work/'jobs.txt').open('w') as jobs, (work/'weight.mem').open('w') as src, \
         (work/'ia.mem').open('w') as ia, (work/'pack.mem').open('w') as packed:
        for mode, blocks, length in cases:
            name, k, n, source, dst, sh = OPS[mode]
            rng = np.random.default_rng([503, mode, length])
            m = blocks*8 if name in ('QK', 'Softmax', 'PV') else blocks
            rolling = name in ('QK', 'Softmax')
            out_range = set(range(dst, dst+(1 if rolling else m)*n//16))
            expected = set(out_range)
            assert max(out_range) < 2048
            if source is not None:
                limit = source+(1 if name == 'PV' else m)*k//16
                assert limit <= 2048 and out_range.isdisjoint(range(source, limit))
            over = 0
            def store(base, x):
                data = x.T.astype(np.int8).tobytes()
                for i in range(0, len(data), 160):
                    addr = base + i//160
                    if rolling and not out_range:
                        out_range.update(expected)
                    out_range.remove(addr)
                    print(addr, data[i:i+160][::-1].hex(), file=packed)

            if name == 'Softmax':
                # Each native word carries 64 interleaved columns of one row.
                a = rng.integers(-32, 33, (m, 10, 1024), dtype=np.int32)
                a[:, :, length:] = 127  # invalid positions must not affect max
                raw = a.reshape(m, 10, 4, 64, 4).transpose(0, 1, 2, 4, 3).astype(np.int8).tobytes()
                payload = b''
                firsts = 0
                for t, x in enumerate(a):
                    y = np.zeros_like(x)
                    y[:, :length] = softmax(x[:, :length])
                    store(dst, y)
            else:
                a = rng.integers(-4, 5, (m, 10, k), dtype=np.int32)
                a[:, :, np.arange(k) % 16 != 15] = 0
                if name == 'PV':
                    a = np.abs(a)
                raw = a.transpose(0, 2, 1).astype(np.int8).tobytes()
                w = rng.integers(-3, 4, (n//256, k, 256), dtype=np.int32)
                payload = ((w[:, :, ::2] & 15) | ((w[:, :, 1::2] & 15) << 4)).astype(np.uint8).tobytes()
                firsts = n//256*m*40
                order = ((t, j) for t in range(m) for j in range(n//256)) if rolling else (
                    (t, j) for j in range(n//256) for t in range(m))
                if name == 'QK':
                    scores = np.empty((10, n), dtype=np.int32)
                for t, j in order:
                    y, count = gemm(a[t], w[j], sh)
                    over += count
                    if name == 'QK':
                        scores[:, j*256:(j+1)*256] = y
                        if j == n//256-1:
                            prob = np.zeros_like(scores)
                            prob[:, :length] = softmax(scores[:, :length])
                            store(dst, prob)
                    else:
                        store(dst + t*(n//16) + j*16, y)
            assert not out_range
            lines(src, payload, 64)
            width = 64 if name == 'Softmax' else 160
            lines(ia, raw, width)
            print(mode, blocks, length, len(payload)//64, len(raw)//width, firsts, m*n//16, file=jobs)
            print(f'op={name} M={10*m} length={length} ACC12_overflows={over}', flush=True)
    return len(cases)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('work', type=Path)
    parser.add_argument('--full', action='store_true')
    parser.add_argument('--op', choices=[o[0] for o in OPS])
    parser.add_argument('--prepare', action='store_true')
    args = parser.parse_args()
    out = args.work.resolve()
    out.mkdir(parents=True, exist_ok=True)
    subprocess.run(['bash', V/'impl/prepare_rtl.sh', out], check=True)
    model = (ROOT/'v3.1/sim/axi_ddr_model.sv').read_text()
    model = model.replace('0:16383', '0:65535').replace('1048576', '4194304')
    (out/'axi_ddr_model.sv').write_text(model)
    cases = generate(out, args.full, args.op)
    if not args.prepare:
        subprocess.run(['vcs', '-full64', '-sverilog', '-timescale=1ns/1ps', '-top', 'tb_v5',
                        '+define+BG_PE_BEHAVIORAL', '+define+V2_ROW_ZERO_GATE',
                        '+define+V2_ACC_SNAPSHOT', '-l', 'compile.log', '-f', 'prepared_rtl/files.f',
                        'axi_ddr_model.sv', V/'sim/tb_v5.sv'], cwd=out, check=True)
        subprocess.run(['./simv', '-l', 'run.log'], cwd=out, check=True)
        if ('V5_PASS' not in (out/'run.log').read_text() or
                len((out/'metrics.csv').read_text().splitlines()) != cases + 1):
            raise RuntimeError('incomplete simulation')
