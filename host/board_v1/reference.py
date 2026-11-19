"""Independent dense integer oracle. Does not call the RTL or BSC algorithm."""
from __future__ import annotations
import struct
from dataclasses import dataclass


def rne_ratio(numerator: int, denominator: int) -> int:
    if denominator <= 0:
        raise ValueError("denominator must be positive")
    q, r = divmod(abs(numerator), denominator)
    q += (2*r > denominator) or (2*r == denominator and (q & 1) != 0)
    return -q if numerator < 0 else q


def quantize(acc: int, bias: int, exponent: int, bits: int = 8) -> int:
    if not -31 <= exponent <= 31 or bits not in (4, 8):
        raise ValueError("invalid PoT configuration")
    acc = ((acc + 2**31) % 2**32) - 2**31
    x = acc + bias
    y = x << exponent if exponent >= 0 else rne_ratio(x, 1 << -exponent)
    return max(-(1 << (bits-1)), min((1 << (bits-1))-1, y))


def dense_gemm(a: list[list[int]], w: list[list[int]], bias: list[int],
               exponents: list[int], out_bits: int = 8) -> list[list[int]]:
    if not a or not w or len(a[0]) != len(w):
        raise ValueError("invalid matrix shapes")
    n = len(w[0])
    if len(bias) != n or len(exponents) != n or any(len(row) != n for row in w):
        raise ValueError("invalid weight/quantization shape")
    if any(len(row) != len(w) for row in a):
        raise ValueError("ragged activation matrix")
    return [[quantize(sum(x*y[c] for x, y in zip(row, w)), bias[c], exponents[c], out_bits)
             for c in range(n)] for row in a]


def softmax_base2(row: list[int]) -> list[int]:
    if not 1 <= len(row) <= 512 or any(not -128 <= x <= 127 for x in row):
        raise ValueError("softmax requires 1..512 signed INT8 values")
    maximum = max(row)
    powers = [(1 << 32) >> (maximum-x) if maximum-x <= 32 else 0 for x in row]
    total = sum(powers)
    return [min(4095, rne_ratio(4095*p, total)) for p in powers]

@dataclass(frozen=True)
class LoadImage:
    region: int
    local_address: int
    data: bytes


def pad16(data: bytes) -> bytes:
    return data + bytes((-len(data)) % 16)


def pack_operands(a: list[list[int]], w: list[list[int]], bias: list[int],
                  exponents: list[int], *, p: int, c: int, act_bits: int = 8,
                  weight_bits: int = 4) -> list[LoadImage]:
    """Prepare RAW two's-complement BG/sign images; complement/+1 remain in RTL.

    Emit just the active K segments of each BG, at the fixed 48-segment stride.
    Inactive tokens/channels and the last partial segment are explicitly zeroed.
    """
    m, k, n = len(a), len(w), len(w[0])
    if p not in (2, 4, 8) or c < 16 or c > 256 or c % 16 or not (1 <= m <= p and 1 <= n <= c and 1 <= k <= 768):
        raise ValueError("invalid hardware profile or dimensions")
    if act_bits not in (4,6,8,10,12) or weight_bits != 4:
        raise ValueError("unsupported operand width")
    if any(len(row)!=k for row in a) or any(len(row)!=n for row in w):
        raise ValueError("ragged matrix")
    if len(bias)!=n or len(exponents)!=n:
        raise ValueError("quantization table shape mismatch")
    if any(not -(1<<(act_bits-1)) <= x < (1<<(act_bits-1)) for row in a for x in row):
        raise ValueError("activation out of range")
    if any(not -(1<<(weight_bits-1)) <= x < (1<<(weight_bits-1)) for row in w for x in row):
        raise ValueError("weight out of range")
    segments=(k+15)//16
    images=[]
    for g in range(act_bits//2):
        data=bytearray()
        for seg in range(segments):
            value=0
            for t in range(p):
                for kk in range(16):
                    ix=16*seg+kk
                    x=a[t][ix] if t<m and ix<k else 0
                    value |= ((x>>(2*g)) & 3) << (2*(16*t+kk))
            data.extend(value.to_bytes(p*4,"little"))
        images.append(LoadImage(0,g*48*p*4,pad16(bytes(data))))
    data=bytearray()
    for seg in range(segments):
        value=0
        for t in range(p):
            for kk in range(16):
                ix=16*seg+kk
                if t<m and ix<k and a[t][ix]<0:
                    value |= 1 << (16*t+kk)
        data.extend(value.to_bytes(p*2,"little"))
    images.append(LoadImage(1,0,pad16(bytes(data))))
    # K-major rows start at a fresh BRAM word, including C=16 or C=48.
    stride = ((c + 31) // 32) * 16
    weights = bytearray(k * stride)
    for kk, row in enumerate(w):
        for cc, value in enumerate(row):
            weights[kk * stride + cc // 2] |= (value & 15) << (4 * (cc % 2))
    images.append(LoadImage(2,0,pad16(weights)))
    q=bytearray(c*8)
    for cc in range(n):
        if not -(1<<31)<=bias[cc]<(1<<31) or not -31<=exponents[cc]<=31:
            raise ValueError("invalid bias/exponent")
        struct.pack_into("<Q",q,cc*8,(bias[cc]&0xffffffff)|((exponents[cc]&127)<<32))
    images.append(LoadImage(3,0,bytes(q)))
    return images
