"""Fixed-size little-endian UART protocol v1; no implicit command retries."""
from __future__ import annotations
import binascii
import struct
from dataclasses import dataclass

PING, WRITE, READ, IMEM_WRITE, RUN, STATUS = range(1, 7)
OK, BAD_FRAME, BAD_OP, BAD_ADDRESS, BUSY, NOT_READY, MEMORY_ERROR = range(7)
REQUEST_MAGIC = b"\xa5\x5a"
RESPONSE_MAGIC = b"\x5a\xa5"

@dataclass(frozen=True)
class Frame:
    op: int
    sequence: int
    address: int = 0
    data: bytes = bytes(16)
    code: int = 0
    auxiliary: int = 0
    version: int = 1
    response: bool = False

    def encode(self) -> bytes:
        if len(self.data) != 16:
            raise ValueError("a frame must contain exactly 16 data bytes")
        body = struct.pack("<BBHHI16sH", self.version, self.op, self.sequence,
                           self.code, self.address, self.data, self.auxiliary)
        crc = binascii.crc_hqx(body, 0xFFFF)
        return (RESPONSE_MAGIC if self.response else REQUEST_MAGIC) + body + struct.pack("<H", crc)

    @classmethod
    def decode(cls, raw: bytes, *, response: bool = True) -> "Frame":
        if len(raw) != 32:
            raise ValueError(f"expected 32 bytes, got {len(raw)}")
        if raw[:2] != (RESPONSE_MAGIC if response else REQUEST_MAGIC):
            raise ValueError("invalid frame magic")
        if binascii.crc_hqx(raw[2:30], 0xFFFF) != int.from_bytes(raw[30:], "little"):
            raise ValueError("CRC16 mismatch")
        version, op, seq, code, address, data, aux = struct.unpack("<BBHHI16sH", raw[2:30])
        if version != 1:
            raise ValueError(f"unsupported protocol version {version}")
        return cls(op, seq, address, data, code, aux, version, response)

    def reply(self, code: int = 0, data: bytes = bytes(16), auxiliary: int = 0) -> "Frame":
        return Frame(self.op | 0x80, self.sequence, self.address, data, code, auxiliary, response=True)
