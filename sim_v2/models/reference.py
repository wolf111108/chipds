"""Independent, executable reference contracts for M00--M11.

Arithmetic uses unbounded Python integers with explicit input/range checks. The
dense oracle never calls the BG path. Owner/queue models advance on accepted
transactions; MacArray and QuantizerPipeline expose exact rising-edge steps.
These models are verification code, not replacement RTL or timing estimators.
"""
from __future__ import annotations

from dataclasses import dataclass, replace
from collections import deque


class ProtocolError(ValueError):
    """A producer/consumer violated the spec, rather than an external job error."""


def require(condition, message):
    if not condition:
        raise ProtocolError(message)


def signed(value, bits):
    value &= (1 << bits) - 1
    return value - (1 << bits) if value & (1 << (bits - 1)) else value


def signed_range(value, bits):
    return -(1 << (bits - 1)) <= value < (1 << (bits - 1))


@dataclass(frozen=True)
class Profile:
    p: int = 8
    c: int = 256
    t: int = 16
    k_max: int = 768
    seg_max: int = 48
    join_depth: int = 4

    def __post_init__(self):
        require(self.p in (2, 4, 8), "supported P is 2, 4, or 8")
        require(16 <= self.c <= 256 and self.c % 16 == 0, "C must be a multiple of 16")
        require((self.t, self.k_max, self.seg_max, self.join_depth) == (16, 768, 48, 4),
                "v2 fixed T/K_MAX/SEG_MAX/JOIN_DEPTH contract")


COMMAND_FIELDS = (("version", 8), ("job_id", 16), ("m_base", 32), ("n_base", 32),
                  ("m_count", 4), ("n_count", 9), ("k_count", 10), ("act_bits", 4),
                  ("weight_bits", 4), ("out_bits", 4), ("skip_enable", 1), ("reserved", 4))


@dataclass(frozen=True)
class Command:
    version: int = 1
    job_id: int = 0
    m_base: int = 0
    n_base: int = 0
    m_count: int = 1
    n_count: int = 1
    k_count: int = 1
    act_bits: int = 8
    weight_bits: int = 8
    out_bits: int = 8
    skip_enable: int = 1
    reserved: int = 0

    def pack(self):
        word, offset = 0, 0
        for name, width in COMMAND_FIELDS:
            value = getattr(self, name)
            require(0 <= value < (1 << width), f"{name} does not fit physical field")
            word |= value << offset
            offset += width
        return word

    @classmethod
    def unpack(cls, word):
        require(0 <= word < 1 << 128, "command is not U128")
        fields, offset = {}, 0
        for name, width in COMMAND_FIELDS:
            fields[name] = (word >> offset) & ((1 << width) - 1)
            offset += width
        return cls(**fields)

    def validate(self, profile=Profile(), qparams=()):
        """External error code in mandatory priority order, with no A/W reads."""
        if self.version != 1 or self.reserved != 0:
            return 1
        if not (1 <= self.m_count <= profile.p and 1 <= self.n_count <= profile.c
                and 1 <= self.k_count <= profile.k_max
                and 0 <= self.m_base <= (1 << 32) - self.m_count
                and 0 <= self.n_base <= (1 << 32) - self.n_count):
            return 2
        if self.act_bits not in (4, 6, 8, 10, 12) or self.weight_bits not in (4, 8) or self.out_bits not in (4, 8):
            return 3
        if qparams:
            for channel in range(self.n_count):
                require(channel < len(qparams), "qtable too short")
                if not qparams[channel].valid:
                    return 4
        return 0


@dataclass(frozen=True)
class QParam:
    bias: int = 0
    exponent: int = 0
    reserved: int = 0

    @property
    def valid(self):
        return signed_range(self.bias, 32) and -31 <= self.exponent <= 31 and self.reserved == 0

    def pack(self):
        require(signed_range(self.bias, 32) and signed_range(self.exponent, 7)
                and 0 <= self.reserved < 1 << 25, "qparam physical width")
        return (self.bias & 0xffffffff) | ((self.exponent & 127) << 32) | (self.reserved << 39)

    @classmethod
    def unpack(cls, word):
        require(0 <= word < 1 << 64, "qparam is not U64")
        return cls(signed(word, 32), signed(word >> 32, 7), word >> 39)


def pot_quantize(acc, bias, exponent, qbits=8):
    """M11 arithmetic: (rounded signed64 value, signed8 result, saturation)."""
    require(signed_range(acc, 32) and signed_range(bias, 32), "acc/bias must be signed32")
    require(-31 <= exponent <= 31 and qbits in (4, 8), "invalid quantizer configuration")
    x = acc + bias
    if exponent >= 0:
        rounded = x * (1 << exponent)
    else:
        denominator = 1 << -exponent
        quotient, remainder = divmod(x, denominator)
        rounded = quotient + int(2 * remainder > denominator or
                                 (2 * remainder == denominator and quotient % 2 != 0))
    low, high = -(1 << (qbits - 1)), (1 << (qbits - 1)) - 1
    return rounded, min(high, max(low, rounded)), int(not low <= rounded <= high)


def dense_gemm(activation, weights, weight_bits=8):
    """Independent dense integer GEMM, no BSC decomposition or sparse helpers."""
    require(weight_bits in (4, 8), "weight mode")
    require(bool(activation) and bool(weights) and bool(weights[0]), "empty matrix")
    k, n = len(weights), len(weights[0])
    require(all(len(row) == k for row in activation) and all(len(row) == n for row in weights), "ragged GEMM")
    return [[sum(a[j] * signed(weights[j][c], weight_bits) for j in range(k))
             for c in range(n)] for a in activation]


@dataclass(frozen=True)
class TileMeta:
    job_id: int
    tile_seq: int
    bank_id: int
    bg_index: int
    seg_id: int
    k_base: int
    token_mask: int
    k_mask: int
    final_tile: bool


def planned_tiles(command, profile=Profile()):
    require(command.validate(profile) == 0, "cannot plan illegal command")
    segments = (command.k_count + 15) // 16
    for g in reversed(range(command.act_bits // 2)):
        for seg in range(segments):
            count = min(16, command.k_count - 16 * seg)
            yield TileMeta(command.job_id, (command.act_bits // 2 - 1 - g) * segments + seg,
                           0, g, seg, 16 * seg, (1 << command.m_count) - 1,
                           (1 << count) - 1, g == 0 and seg == segments - 1)


@dataclass(frozen=True)
class ZeroMaskResult:
    bg: tuple
    sign: tuple
    keep: int
    rank: tuple
    edn: int


def zero_mask(raw_bg, signs, token_mask, k_mask, bg_index, skip_enable=True):
    """M05: normalize once, lowest-BG +1 only in the zero predicate."""
    p = len(raw_bg)
    require(p > 0 and len(signs) == p and all(len(r) == 16 for r in raw_bg)
            and all(len(r) == 16 for r in signs), "tile must have P x 16 lanes")
    require(0 <= token_mask < 1 << p and 0 <= k_mask < 1 << 16 and 0 <= bg_index < 6, "mask/BG range")
    bg, sg = [[0] * 16 for _ in range(p)], [[0] * 16 for _ in range(p)]
    keep = 0
    for k in range(16):
        nonzero = False
        for t in range(p):
            require(0 <= raw_bg[t][k] <= 3 and signs[t][k] in (0, 1), "raw BG/sign width")
            if ((token_mask >> t) & 1) and ((k_mask >> k) & 1):
                sg[t][k] = signs[t][k]
                bg[t][k] = raw_bg[t][k] ^ (3 if signs[t][k] else 0)
                nonzero |= bg[t][k] + int(bool(signs[t][k]) and bg_index == 0) != 0
        if (k_mask >> k) & 1 and (not skip_enable or nonzero):
            keep |= 1 << k
    rank = tuple((keep & ((1 << k) - 1)).bit_count() for k in range(16))
    return ZeroMaskResult(tuple(map(tuple, bg)), tuple(map(tuple, sg)), keep, rank, keep.bit_count())


def addr_compact(keep, rank=None):
    """M06: 16 address slots; address zero is valid, unused slots are zero."""
    require(0 <= keep < 1 << 16, "keep must be U16")
    expected_rank = tuple((keep & ((1 << k) - 1)).bit_count() for k in range(16))
    if rank is not None:
        require(tuple(rank) == expected_rank, "rank must be exclusive prefix of keep")
    result = [k for k in range(16) if (keep >> k) & 1]
    return tuple(result + [0] * (16 - len(result)))


@dataclass(frozen=True)
class Descriptor:
    meta: TileMeta
    keep: int
    edn: int
    addresses: tuple

    def validate(self):
        require(self.edn == self.keep.bit_count() and self.addresses == addr_compact(self.keep), "invalid descriptor")
        require(self.keep & ~self.meta.k_mask == 0, "keep outside k_mask")


@dataclass(frozen=True)
class IssuePack:
    meta: TileMeta
    k_local: int
    bg: tuple
    sign: tuple

    @property
    def k_abs(self):
        return self.meta.k_base + self.k_local


@dataclass(frozen=True)
class WeightRequest:
    job_id: int
    req_id: int
    tile_seq: int
    bg_index: int
    k_abs: int


@dataclass(frozen=True)
class MacPack:
    issue: IssuePack
    weights: tuple


class ReadPort:
    """M02 independent non-stallable RAM response reservations, minimum 2 edges."""
    def __init__(self, capacity, latency=2):
        self.capacity, self.latency = capacity, latency
        self.reset()

    def reset(self):
        self.cycle = 0
        self.queue = deque()

    @property
    def ready(self):
        return len(self.queue) < self.capacity

    def request(self, tag, value):
        require(self.ready, "RAM response credit exhausted")
        self.queue.append((self.cycle + self.latency, tag, value))

    def step(self, response_ready=True):
        self.cycle += 1
        if self.queue and self.queue[0][0] <= self.cycle and response_ready:
            _, tag, value = self.queue.popleft()
            return tag, value
        return None

    @property
    def reserved(self):
        return len(self.queue)


class OperandStore:
    """M02 region image, initialization monitor, load response and read credits."""
    def __init__(self, profile=Profile()):
        self.profile = profile
        p, c = profile.p, profile.c
        sizes = (6 * 48 * p * 4, 48 * p * 2, 768 * c, 8 * c)
        self.memory = [bytearray((size + 15) // 16 * 16) for size in sizes]
        self.initialized = [bytearray(len(data)) for data in self.memory]
        self.load_response = None
        self.act_port, self.weight_port = ReadPort(2), ReadPort(4)

    def reset(self):
        """Retain RAM bytes; invalidate the verification initialization contract."""
        self.load_response = None
        self.act_port.reset()
        self.weight_port.reset()
        self.initialized = [bytearray(len(data)) for data in self.memory]

    @property
    def load_idle(self):
        return self.load_response is None

    def load(self, region, word_addr, data, strb=0xffff, enabled=True):
        require(enabled and self.load_idle, "load not accepted: busy or outstanding response")
        require(0 <= region < 4 and 0 <= word_addr < 65536 and 0 <= data < 1 << 128 and 0 <= strb < 65536,
                "load physical field width")
        offset = word_addr * 16
        code = int(offset >= len(self.memory[region]))
        if not code:
            for byte in range(16):
                if (strb >> byte) & 1:
                    self.memory[region][offset + byte] = (data >> (8 * byte)) & 255
                    self.initialized[region][offset + byte] = 1
        self.load_response = (region, word_addr, code)
        return self.load_response

    def accept_load_response(self):
        require(self.load_response is not None, "no load response")
        response, self.load_response = self.load_response, None
        return response

    def read_bytes(self, region, start, size):
        require(0 <= start and start + size <= len(self.memory[region]), "read outside region")
        require(all(self.initialized[region][start:start + size]), "read of uninitialized image byte")
        return self.memory[region][start:start + size]

    def read_activation(self, meta):
        p = self.profile.p
        require(0 <= meta.bg_index < 6 and 0 <= meta.seg_id < 48 and meta.k_base == meta.seg_id * 16, "ACT address/tag")
        bg_word = int.from_bytes(self.read_bytes(0, (meta.bg_index * 48 + meta.seg_id) * p * 4, p * 4), "little")
        sign_word = int.from_bytes(self.read_bytes(1, meta.seg_id * p * 2, p * 2), "little")
        bg = tuple(tuple((bg_word >> (2 * (t * 16 + k))) & 3 for k in range(16)) for t in range(p))
        sg = tuple(tuple((sign_word >> (t * 16 + k)) & 1 for k in range(16)) for t in range(p))
        return bg, sg

    def read_weights(self, k_abs):
        require(0 <= k_abs < 768, "weight address")
        return tuple(self.read_bytes(2, k_abs * self.profile.c, self.profile.c))

    def read_qparam(self, channel):
        require(0 <= channel < self.profile.c, "qparam channel")
        return QParam.unpack(int.from_bytes(self.read_bytes(3, 8 * channel, 8), "little"))

    def request_activation(self, meta):
        self.act_port.request(meta, self.read_activation(meta))

    def request_weight(self, request):
        self.weight_port.request(request, self.read_weights(request.k_abs))

    def load_image(self, activation, weights, qparams, act_bits, weight_bits=8):
        """Host adapter: fixed profile strides, all unused image bytes initialized zero."""
        p, c = self.profile.p, self.profile.c
        require(0 < len(activation) <= p and 0 < len(weights) <= 768, "image shape")
        n, k_count = len(weights[0]), len(weights)
        require(0 < n <= c and len(qparams) >= n and all(len(r) == k_count for r in activation)
                and all(len(r) == n for r in weights), "image shape mismatch")
        require(act_bits in (4, 6, 8, 10, 12) and weight_bits in (4, 8), "image mode")
        regions = [bytearray(len(data)) for data in self.memory]
        for t, row in enumerate(activation):
            for k, value in enumerate(row):
                require(signed_range(value, act_bits), "activation outside declared precision")
                seg, local = divmod(k, 16)
                lane = t * 16 + local
                pos = seg * p * 2 + lane // 8
                regions[1][pos] |= int(value < 0) << (lane % 8)
                for g in range(act_bits // 2):
                    bit = 2 * lane
                    pos = (g * 48 + seg) * p * 4 + bit // 8
                    regions[0][pos] |= ((value >> (2 * g)) & 3) << (bit % 8)
        for k, row in enumerate(weights):
            for channel, value in enumerate(row):
                # A physical W4 byte can contain any high nibble.
                require(-128 <= value <= 255, "weight byte")
                regions[2][k * c + channel] = value & 255
        for channel, param in enumerate(qparams[:c]):
            regions[3][8 * channel:8 * channel + 8] = param.pack().to_bytes(8, "little")
        for region, image in enumerate(regions):
            for offset in range(0, len(image), 16):
                self.load(region, offset // 16, int.from_bytes(image[offset:offset + 16], "little"))
                self.accept_load_response()


class PrepareBank:
    """M04 owner states; tile acceptance, DETECT and COMPACT are separate edges."""
    def __init__(self, bank_id):
        require(bank_id in (0, 1), "bank id")
        self.bank_id = bank_id
        self.reset()

    def reset(self):
        self.state, self.meta, self.result, self.descriptor = "FREE", None, None, None
        self.raw = self.signs = None

    def reserve(self, meta, skip_enable):
        require(self.state == "FREE" and meta.bank_id == self.bank_id, "invalid bank reservation")
        self.meta, self.skip_enable, self.state = meta, bool(skip_enable), "FETCH"

    def receive(self, meta, raw_bg, signs):
        require(self.state == "FETCH" and meta == self.meta, "unexpected ACT response/tag")
        self.raw, self.signs, self.state = tuple(map(tuple, raw_bg)), tuple(map(tuple, signs)), "DETECT"

    def step(self):
        if self.state == "DETECT":
            m = self.meta
            self.result = zero_mask(self.raw, self.signs, m.token_mask, m.k_mask, m.bg_index, self.skip_enable)
            self.state = "COMPACT"
        elif self.state == "COMPACT":
            r = self.result
            self.descriptor = Descriptor(self.meta, r.keep, r.edn, addr_compact(r.keep, r.rank))
            self.state = "READY"

    def accept_descriptor(self):
        require(self.state == "READY", "descriptor not ready")
        self.state = "ACTIVE"
        return self.descriptor

    def lookup(self, k_local):
        require(self.state == "ACTIVE" and 0 <= k_local < 16 and (self.descriptor.keep >> k_local) & 1,
                "lookup outside active effective addresses")
        return tuple(row[k_local] for row in self.result.bg), tuple(row[k_local] for row in self.result.sign)

    def release(self, tile_seq):
        require(self.state == "ACTIVE" and tile_seq == self.meta.tile_seq, "release owner/tag mismatch")
        self.reset()


class Frontend:
    """M03 deterministic plan, stable candidate, two owners, ordered descriptors."""
    def __init__(self, command, profile=Profile()):
        self.command, self.profile = command, profile
        self.plan = list(planned_tiles(command, profile))
        self.banks = [PrepareBank(0), PrepareBank(1)]
        self.cursor = self.desc_cursor = 0
        self.candidate = None

    def request(self):
        if self.candidate is None and self.cursor < len(self.plan):
            free = next((b.bank_id for b in self.banks if b.state == "FREE"), None)
            if free is not None:
                self.candidate = replace(self.plan[self.cursor], bank_id=free)
        return self.candidate

    def accept_request(self):
        meta = self.request()
        require(meta is not None, "no candidate ACT request")
        self.banks[meta.bank_id].reserve(meta, self.command.skip_enable)
        self.cursor += 1
        self.candidate = None
        return meta

    def receive(self, meta, raw_bg, signs):
        require(meta.bank_id in (0, 1), "ACT bank tag")
        self.banks[meta.bank_id].receive(meta, raw_bg, signs)

    def step(self):
        for bank in self.banks:
            bank.step()

    def descriptor(self):
        return next((bank.descriptor for bank in self.banks
                     if bank.state == "READY" and bank.meta.tile_seq == self.desc_cursor), None)

    def accept_descriptor(self):
        desc = self.descriptor()
        require(desc is not None, "next descriptor not ready")
        self.banks[desc.meta.bank_id].accept_descriptor()
        self.desc_cursor += 1
        return desc

    def release(self, bank_id, tile_seq):
        self.banks[bank_id].release(tile_seq)

    @property
    def idle(self):
        return self.cursor == len(self.plan) and self.candidate is None and all(b.state == "FREE" for b in self.banks)


class SparseIssue:
    """M07 cursor advances only on issue fire; every descriptor closes once."""
    def __init__(self):
        self.reset()

    def reset(self):
        self.state, self.desc, self.cursor = "WAIT_DESC", None, 0

    def accept_descriptor(self, desc):
        require(self.state == "WAIT_DESC", "issue owns previous descriptor")
        desc.validate()
        self.desc, self.cursor = desc, 0
        self.state = "ISSUE" if desc.edn else "CLOSE"

    def peek(self, lookup, run_enable=True):
        if self.state != "ISSUE" or not run_enable:
            return None
        k = self.desc.addresses[self.cursor]
        bg, sg = lookup(k)
        return IssuePack(self.desc.meta, k, tuple(bg), tuple(sg))

    def accept_issue(self, lookup, run_enable=True):
        pack = self.peek(lookup, run_enable)
        require(pack is not None, "no issue available")
        self.cursor += 1
        if self.cursor == self.desc.edn:
            self.state = "CLOSE"
        return pack

    def close(self):
        require(self.state == "CLOSE", "no closing descriptor")
        desc = self.desc
        self.reset()
        return (desc.meta.bank_id, desc.meta.tile_seq), (desc.meta.tile_seq, desc.edn,
                desc.meta.k_mask.bit_count(), desc.meta.final_tile)


class OperandJoin:
    """M08 four reserved slots; responses may arrive out of order, MAC may not."""
    def __init__(self, command, profile=Profile()):
        self.command, self.profile = command, profile
        self.reset()

    def reset(self):
        self.slots = [None] * self.profile.join_depth
        self.head = self.tail = self.count = 0

    def request(self, issue):
        if self.count == self.profile.join_depth:
            return None
        require(issue.meta.job_id == self.command.job_id and 0 <= issue.k_abs < self.command.k_count
                and 0 <= issue.meta.bg_index < self.command.act_bits // 2, "issue tag outside context")
        return WeightRequest(issue.meta.job_id, self.tail, issue.meta.tile_seq, issue.meta.bg_index, issue.k_abs)

    def accept_issue(self, issue, w_req_ready=True):
        request = self.request(issue)
        if request is None or not w_req_ready:
            return None
        require(self.slots[self.tail] is None, "tail slot already owned")
        self.slots[self.tail] = [request, issue, None]
        self.tail = (self.tail + 1) % self.profile.join_depth
        self.count += 1
        return request

    def accept_weight(self, request, weights):
        require(0 <= request.req_id < self.profile.join_depth, "response slot")
        slot = self.slots[request.req_id]
        require(slot is not None and slot[0] == request and slot[2] is None, "unmatched or duplicate response")
        require(len(weights) == self.profile.c, "weight response lane count")
        slot[2] = tuple((weights[c] & 255) if c < self.command.n_count else 0 for c in range(self.profile.c))

    def peek(self):
        slot = self.slots[self.head]
        return MacPack(slot[1], slot[2]) if slot is not None and slot[2] is not None else None

    def accept_mac(self):
        packet = self.peek()
        require(packet is not None, "head weight has not returned")
        self.slots[self.head] = None
        self.head = (self.head + 1) % self.profile.join_depth
        self.count -= 1
        return packet

    @property
    def empty(self):
        return self.count == 0


class MacArray:
    """M09 E1 acceptance -> E4 retirement, valid/tag shift through bubbles."""
    def __init__(self, command, profile=Profile()):
        self.command, self.profile = command, profile
        self.reset()

    def reset(self):
        self.acc = [[0] * self.profile.c for _ in range(self.profile.p)]
        self.pipeline = [None] * 3
        self.seen = set()

    def step(self, packet=None, enabled=True, reset=False):
        if reset:
            self.reset()
            return None
        require(packet is None or enabled, "MAC accepted while disabled")
        if packet is not None:
            issue = packet.issue
            key = (issue.meta.job_id, issue.meta.tile_seq, issue.k_abs)
            require(key not in self.seen and issue.meta.job_id == self.command.job_id,
                    "duplicate MAC or wrong job")
            require(0 <= issue.meta.bg_index < self.command.act_bits // 2 and 0 <= issue.k_abs < self.command.k_count,
                    "MAC BG/K outside job")
            require(len(issue.bg) == self.profile.p and len(issue.sign) == self.profile.p and len(packet.weights) == self.profile.c,
                    "MAC lane width")
            require(all(0 <= bg <= 3 for bg in issue.bg) and all(s in (0, 1) for s in issue.sign), "MAC BG/sign width")
            self.seen.add(key)
        retired = self.pipeline[-1]
        self.pipeline = [packet, self.pipeline[0], self.pipeline[1]]
        if retired is not None:
            issue = retired.issue
            g = issue.meta.bg_index
            for t in range(self.command.m_count):
                magnitude = issue.bg[t] + int(issue.sign[t] and g == 0)
                coefficient = -magnitude if issue.sign[t] else magnitude
                for c in range(self.command.n_count):
                    self.acc[t][c] += coefficient * signed(retired.weights[c], self.command.weight_bits) * (1 << (2 * g))
                    require(signed_range(self.acc[t][c], 32), "legal-job accumulator overflow")
        return retired

    @property
    def pipe_empty(self):
        return all(item is None for item in self.pipeline)


@dataclass(frozen=True)
class QuantInput:
    acc: int
    bias: int
    exponent: int
    qbits: int
    meta: int


@dataclass(frozen=True)
class QuantOutput:
    q: int
    saturated: int
    meta: int


def result_meta(command, token, channel):
    return (command.job_id | ((command.m_base + token) << 16) | ((command.n_base + channel) << 48)
            | (int(token == 0 and channel == 0) << 80)
            | (int(token == command.m_count - 1 and channel == command.n_count - 1) << 81))


class ResultReader:
    """M10 token-major semantic serializer; peek holds until qin fire."""
    def __init__(self, command, accumulators, qparams):
        self.command = command
        self.acc = tuple(map(tuple, accumulators))
        self.params = tuple(qparams)
        self.index = 0
        require(len(self.acc) >= command.m_count and all(len(r) >= command.n_count for r in self.acc)
                and len(self.params) >= command.n_count, "reader table dimensions")

    def peek(self, emit_enable=True):
        if self.empty or not emit_enable:
            return None
        t, c = divmod(self.index, self.command.n_count)
        param = self.params[c]
        return QuantInput(self.acc[t][c], param.bias, param.exponent, self.command.out_bits, result_meta(self.command, t, c))

    def accept(self, emit_enable=True):
        item = self.peek(emit_enable)
        require(item is not None, "reader has no valid input")
        self.index += 1
        return item

    @property
    def empty(self):
        return self.index == self.command.m_count * self.command.n_count


class QuantizerPipeline:
    """M11 exact three-stage elastic occupancy and arithmetic, edge-before returns.

    step(item, ready) returns (input_fire, consumed_output). Re-present item when
    input_fire is False. Output produced at E3 is first consumable at E4.
    """
    def __init__(self):
        self.reset()

    def reset(self):
        self.stages = [None, None, None]

    def readiness(self, out_ready):
        r2 = self.stages[2] is None or out_ready
        r1 = self.stages[1] is None or r2
        r0 = self.stages[0] is None or r1
        return r0, r1, r2

    @property
    def output(self):
        return self.stages[2]

    @property
    def empty(self):
        return all(s is None for s in self.stages)

    def step(self, item=None, out_ready=True, reset=False):
        if reset:
            self.reset()
            return False, None
        old = self.stages[:]
        r0, r1, r2 = self.readiness(out_ready)
        consumed = old[2] if out_ready else None
        if r2:
            if old[1] is None:
                self.stages[2] = None
            else:
                z, bits, meta = old[1]
                lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
                self.stages[2] = QuantOutput(min(hi, max(lo, z)), int(not lo <= z <= hi), meta)
        if r1:
            if old[0] is None:
                self.stages[1] = None
            else:
                accepted = old[0]
                z, _, _ = pot_quantize(accepted.acc, accepted.bias, accepted.exponent, accepted.qbits)
                self.stages[1] = (z, accepted.qbits, accepted.meta)
        if r0:
            if item is not None:
                pot_quantize(item.acc, item.bias, item.exponent, item.qbits)
                require(0 <= item.meta < 1 << 82, "metadata width")
            self.stages[0] = item
        return item is not None and r0, consumed


class JobController:
    """M01 contract FSM, error precedence, drain closure and frozen status.

    Call accept_command once on command fire. Each step is one following rising
    edge; busy_cycles includes CHECK/START/RUN/DRAIN/EMIT, excludes STATUS. CHECK
    performs one active QPARAM check per edge after basic field validation.
    """
    def __init__(self, profile=Profile()):
        self.profile = profile
        self.reset()

    def reset(self):
        self.state, self.context, self.status = "IDLE", None, None
        self.params = ()
        self.scan = self.issued = self.retired = self.pending = self.skipped = self.outputs = self.busy_cycles = self.stalls = 0
        self.closed_edn = 0
        self.input_closed = False
        self.closed_tiles = set()

    def command_ready(self, load_valid=False, load_idle=True):
        return self.state == "IDLE" and not load_valid and load_idle

    def accept_command(self, command, qparams, load_valid=False, load_idle=True):
        require(self.command_ready(load_valid, load_idle), "command loses arbitration or busy")
        self.reset()
        self.context, self.params, self.state = command, tuple(qparams), "CHECK"

    def _status(self, code):
        self.status = dict(job_id=self.context.job_id, code=code, busy_cycles=self.busy_cycles,
                           issued_packs=self.issued, retired_packs=self.retired, skipped_packs=self.skipped,
                           output_count=self.outputs, output_stall_cycles=self.stalls)
        self.state = "STATUS"

    def step(self, issue_fire=False, mac_retire=False, tile_issued=None, join_empty=False,
             pipe_empty=False, frontend_idle=False, out_fire=False, out_last=False,
             out_stall=False, status_ready=False, reset=False):
        if reset:
            self.reset()
            return None
        require(not issue_fire or self.state == "RUN", "new issue outside RUN")
        require(not mac_retire or self.state in ("RUN", "DRAIN"), "retire outside compute")
        require(tile_issued is None or self.state == "RUN", "tile close outside RUN")
        require(not out_fire or self.state == "EMIT", "output before drain")
        require(not out_stall or self.state == "EMIT", "output stall outside EMIT")
        require(not (out_fire and out_stall), "out cannot fire and stall together")
        if self.state == "STATUS":
            if status_ready:
                old = dict(self.status)
                self.reset()
                return old
            return None
        if self.state == "IDLE":
            require(not any((issue_fire, mac_retire, tile_issued is not None, out_fire)), "events in IDLE")
            return None
        self.busy_cycles = (self.busy_cycles + 1) & ((1 << 64) - 1)
        if self.state == "CHECK":
            code = self.context.validate(self.profile)
            if code:
                self._status(code)
            else:
                require(self.scan < len(self.params), "missing qtable")
                if not self.params[self.scan].valid:
                    self._status(4)
                else:
                    self.scan += 1
                    if self.scan == self.context.n_count:
                        self.state = "START"
            return None
        if self.state == "START":
            self.state = "RUN"
            return None
        if self.state in ("RUN", "DRAIN"):
            require(not mac_retire or self.pending > 0, "retirement has no prior in-flight packet")
            self.issued += int(issue_fire)
            self.retired += int(mac_retire)
            self.pending += int(issue_fire) - int(mac_retire)
            require(0 <= self.pending <= 7, "pending underflow/overflow")
            if tile_issued is not None:
                seq, edn, k_valid, final = tile_issued
                require(self.state == "RUN" and seq == len(self.closed_tiles) and seq not in self.closed_tiles
                        and 0 <= edn <= k_valid <= 16, "tile close order/count")
                plan = list(planned_tiles(self.context, self.profile))
                require(seq < len(plan) and bool(final) == plan[seq].final_tile
                        and k_valid == plan[seq].k_mask.bit_count(), "tile close does not match plan")
                require(self.closed_edn + edn == self.issued,
                        "tile close EDN disagrees with accepted issue count")
                self.closed_edn += edn
                self.closed_tiles.add(seq)
                self.skipped += k_valid - edn
                if final:
                    self.input_closed, self.state = True, "DRAIN"
                    return None  # Never shortcut RUN directly to EMIT.
            if self.state == "DRAIN" and self.input_closed and self.pending == 0 and join_empty and pipe_empty and frontend_idle:
                self.state = "EMIT"
        elif self.state == "EMIT":
            self.stalls = (self.stalls + int(out_stall)) & ((1 << 64) - 1)
            if out_fire:
                self.outputs += 1
                expected = self.context.m_count * self.context.n_count
                require(self.outputs <= expected and bool(out_last) == (self.outputs == expected), "last/count mismatch")
                if out_last:
                    self._status(0)
        return None


def sparse_gemm(activation, weights, act_bits=8, weight_bits=8, skip_enable=True):
    """Independent sign-aware BG reconstruction plus shared-token keep predicate."""
    require(act_bits in (4, 6, 8, 10, 12) and weight_bits in (4, 8), "precision")
    require(bool(activation) and bool(weights) and bool(weights[0]), "empty sparse GEMM")
    m, k_count, n = len(activation), len(weights), len(weights[0])
    require(all(len(r) == k_count for r in activation) and all(len(r) == n for r in weights), "ragged sparse GEMM")
    require(all(signed_range(a, act_bits) for row in activation for a in row), "activation precision")
    accumulators = [[0] * n for _ in range(m)]
    issued, skipped, trace = 0, 0, []
    for g in reversed(range(act_bits // 2)):
        for k in range(k_count):
            signs = [int(activation[t][k] < 0) for t in range(m)]
            bg = [((activation[t][k] >> (2 * g)) & 3) ^ (3 if signs[t] else 0) for t in range(m)]
            coefficients = [(-1 if signs[t] else 1) * (bg[t] + int(signs[t] and g == 0)) for t in range(m)]
            if skip_enable and not any(coefficients):
                skipped += 1
                continue
            issued += 1
            contribution = [[coefficients[t] * signed(weights[k][c], weight_bits) * (1 << (2 * g)) for c in range(n)] for t in range(m)]
            for t in range(m):
                for c in range(n):
                    accumulators[t][c] += contribution[t][c]
                    require(signed_range(accumulators[t][c], 32), "accumulator overflow")
            trace.append(dict(g=g, k=k, bg=bg, sign=signs, coefficient=coefficients,
                              weight=[signed(w, weight_bits) for w in weights[k]], contribution=contribution,
                              sum_after=[r[:] for r in accumulators]))
    return accumulators, issued, skipped, trace


class ReferenceModel:
    """M00 complete external transaction oracle, independent dense arithmetic.

    run returns results and workload counters; busy/stall cycles depend on the
    actual DUT schedule and are verified by JobController/monitors separately.
    """
    def __init__(self, profile=Profile()):
        self.profile = profile
        self.store = OperandStore(profile)

    def run(self, command):
        require(self.store.load_idle, "command accepted before load response consumed")
        code = command.validate(self.profile)
        if code:
            return dict(code=code, outputs=[], issued_packs=0, retired_packs=0,
                        skipped_packs=0, output_count=0, accumulators=[], trace=[])
        params = []
        for channel in range(command.n_count):
            param = self.store.read_qparam(channel)
            if not param.valid:
                return dict(code=4, outputs=[], issued_packs=0, retired_packs=0,
                            skipped_packs=0, output_count=0, accumulators=[], trace=[])
            params.append(param)
        activation = [[0] * command.k_count for _ in range(command.m_count)]
        for tile in planned_tiles(command, self.profile):
            bg, _ = self.store.read_activation(tile)
            for t in range(command.m_count):
                for k in range(16):
                    if tile.k_base + k < command.k_count:
                        activation[t][tile.k_base + k] |= bg[t][k] << (2 * tile.bg_index)
        activation = [[signed(a, command.act_bits) for a in row] for row in activation]
        # The independent sign image is contractually consistent with raw BGs.
        for seg in range((command.k_count + 15) // 16):
            tile = TileMeta(command.job_id, 0, 0, 0, seg, seg * 16, 0, 0, False)
            _, signs = self.store.read_activation(tile)
            for t in range(command.m_count):
                for k in range(min(16, command.k_count - seg * 16)):
                    require(signs[t][k] == int(activation[t][seg * 16 + k] < 0), "inconsistent sign/BG image")
        weights = [self.store.read_weights(k)[:command.n_count] for k in range(command.k_count)]
        acc = dense_gemm(activation, weights, command.weight_bits)
        sparse_acc, issued, skipped, trace = sparse_gemm(activation, weights, command.act_bits, command.weight_bits, command.skip_enable)
        require(acc == sparse_acc, "independent dense and BG oracles disagree")
        reader, outputs = ResultReader(command, acc, params), []
        while not reader.empty:
            item = reader.accept()
            _, q, sat = pot_quantize(item.acc, item.bias, item.exponent, item.qbits)
            outputs.append(QuantOutput(q, sat, item.meta))
        return dict(code=0, outputs=outputs, accumulators=acc, issued_packs=issued,
                    retired_packs=issued, skipped_packs=skipped, output_count=len(outputs), trace=trace)
