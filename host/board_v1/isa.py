"""64-byte instruction encoding. Addresses are bytes; LOAD count is words."""
from __future__ import annotations
import struct
from dataclasses import dataclass

@dataclass(frozen=True)
class Instruction:
    opcode: int
    source: int = 0
    destination: int = 0
    count: int = 0
    region: int = 0
    command: int = 0

    def encode(self) -> bytes:
        if not 0 <= self.opcode <= 3 or not 0 <= self.region <= 3:
            raise ValueError("invalid opcode/region")
        version = 2 if self.opcode == 2 or (self.opcode == 1 and self.region == 2) else 1
        fields = [self.opcode | (version << 8) | (self.region << 16), self.source,
                  self.destination, self.count]
        if any(not 0 <= x < 2**32 for x in fields) or not 0 <= self.command < 2**128:
            raise ValueError("instruction field does not fit its wire width")
        return struct.pack("<4I", *fields) + self.command.to_bytes(16, "little") + bytes(32)

    @classmethod
    def load(cls, region: int, source: int, destination: int, words: int) -> "Instruction":
        return cls(1, source, destination, words, region)

    @classmethod
    def gemm(cls, command: int, destination: int) -> "Instruction":
        return cls(2, destination=destination, command=command)

    @classmethod
    def softmax(cls, source: int, destination: int, length: int) -> "Instruction":
        return cls(3, source, destination, length)


def gemm_command(m: int, n: int, k: int, *, act_bits: int = 8,
                 weight_bits: int = 4, out_bits: int = 8, skip: bool = True,
                 job: int = 1, m_base: int = 0, n_base: int = 0) -> int:
    if not (1 <= m <= 8 and 1 <= n <= 256 and 1 <= k <= 768):
        raise ValueError("GEMM shape outside v2 limits")
    if act_bits not in (4, 6, 8, 10, 12) or weight_bits != 4 or out_bits not in (4, 8):
        raise ValueError("unsupported numeric mode")
    if not (0 <= job <= 65535 and 0 <= m_base <= 2**32-m and 0 <= n_base <= 2**32-n):
        raise ValueError("job ID or coordinate range is invalid")
    return (1 | job << 8 | m_base << 24 | n_base << 56 | m << 88 | n << 92 |
            k << 101 | act_bits << 111 | weight_bits << 115 | out_bits << 119 | int(skip) << 123)
