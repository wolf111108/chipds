#!/usr/bin/env python3
"""Exhaustive integer proof by enumeration of the supported packing domain.

This supplements RTL simulation; it is not itself a test of the Verilog.
"""

def unpack(p: int, d0: int, d1: int) -> tuple[int, int, int, int]:
    biased00 = p & 1023
    raw01 = (p >> 10) & 1023
    if raw01 & 512:
        raw01 -= 1024
    upper = (p >> 20) + int(raw01 < 0)
    biased10 = upper & 1023
    raw11 = upper >> 10
    return biased00 - (d0 << 7), raw01, biased10 - (d1 << 7), raw11


def main() -> None:
    count = 0
    for d0 in range(5):
        for d1 in range(5):
            a = d0 + (d1 << 20)
            assert 0 <= a < (1 << 24)
            for w0 in range(-128, 128):
                for w1 in range(-128, 128):
                    b = (w0 + 128) + (w1 << 10)
                    assert -(1 << 17) <= b < (1 << 17)
                    p = a * b
                    assert -(1 << 42) <= p < (1 << 42)
                    actual = unpack(p, d0, d1)
                    expected = d0*w0, d0*w1, d1*w0, d1*w1
                    assert actual == expected, (d0, d1, w0, w1, actual, expected)
                    count += 1
    print(f"PASS packing mathematics: {count} combinations (D0,D1=0..4; W0,W1=all INT8)")


if __name__ == "__main__":
    main()
