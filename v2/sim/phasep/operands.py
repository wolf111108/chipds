"""Read Phase P trace schema v1 and construct bit-exact v2 GEMM tile operands."""

from dataclasses import dataclass
import hashlib
import json
from pathlib import Path

import numpy as np


def require(condition, message):
    if not condition:
        raise ValueError(message)


def _payload(root, descriptor, filename):
    require(descriptor["file"] == filename, f"Expected trace file {filename}")
    with (root / filename).open("rb") as stream:
        require(stream.read(4) == b"PK\x03\x04", f"{filename}: expected an NPZ archive")
        stream.seek(0)
        checksum = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            checksum.update(chunk)
        require(checksum.hexdigest() == descriptor["sha256"], f"{filename}: SHA-256 mismatch")
        stream.seek(0)
        with np.load(stream, allow_pickle=False) as archive:
            return dict(archive)


def _array(data, key, dtype, shape):
    a = data[key]
    require(a.dtype == dtype and a.shape == shape,
            f"{key}: expected {np.dtype(dtype)} {shape}, got {a.dtype} {a.shape}")
    return a


def unpack_weight(packed, n, k):
    """Decode the flat, output-major W4 stream; an odd K does not pad rows."""
    codes = np.empty(2 * packed.size, dtype=np.int8)
    codes[::2] = packed & 15
    codes[1::2] = packed >> 4
    codes[codes >= 8] -= 16
    return codes[:n*k].reshape(n, k)


def pack_words(rows, bits):
    """Pack signed A8 or W4 per K row. RTL lane zero occupies the low bits."""
    rows = np.asarray(rows)
    require(bits in (4, 8) and rows.ndim == 2 and rows.shape[1] > 0 and rows.dtype.kind in "iu",
            "Expected two-dimensional integer A8/W4 rows")
    limit = 1 << (bits - 1)
    require(not np.any(rows < -limit) and not np.any(rows >= limit), f"INT{bits} overflow")
    octets = rows.astype(np.uint8)
    if bits == 4:
        octets &= 15
        if rows.shape[1] % 2:
            octets = np.pad(octets, ((0, 0), (0, 1)))
        octets = octets[:, ::2] | (octets[:, 1::2] << 4)
    return [int.from_bytes(row.tobytes(), "little") for row in octets]


def signed_digits(a, plane):
    """Signed, unweighted radix-4 digits; negative A8 has the +1 correction in plane 0."""
    require(plane in range(4), "digit plane must be in 0..3")
    values = np.asarray(a, dtype=np.int16)
    neg = values < 0
    magnitude = np.where(neg, -values - 1, values)
    digits = (magnitude >> (2 * plane)) & 3
    return np.where(neg, -digits - int(plane == 0), digits).astype(np.int8)


def issue_count(digits):
    """The 16-K windows emit one issue for each K with any nonzero token digit."""
    # Windows and tail lanes partition K; they do not change this sum.
    return int(np.count_nonzero(np.any(digits, axis=0)))


@dataclass
class Step:
    index: int
    a: np.ndarray       # [M,K], normal A8
    w: np.ndarray       # [N,K], exact W4 after this step's dynamic channel mask
    normal: np.ndarray  # [M,N], captured normal branch including integer bias


@dataclass
class Tile:
    a: np.ndarray       # [P,K]
    w: np.ndarray       # [C,K]
    valid_m: int
    valid_n: int

    def plane(self, g):
        digits = signed_digits(self.a, g)
        return digits.astype(np.int32) @ self.w.astype(np.int32).T, issue_count(digits)


def tile_inputs(st, m0, n0, p=8, c=256):
    """Take a tile at zero-based element coordinates and pad inactive lanes with zero."""
    m, k = st.a.shape
    n = st.w.shape[0]
    require(0 <= m0 < m and 0 <= n0 < n and p >= 2 and p % 2 == 0 and c > 0,
            f"Invalid tile origin or geometry: ({m0},{n0}), P{p} C{c}")
    valid_m, valid_n = min(m - m0, p), min(n - n0, c)
    a = np.zeros((p, k), dtype=np.int8)
    w = np.zeros((c, k), dtype=np.int8)
    a[:valid_m] = st.a[m0:m0+valid_m]
    w[:valid_n] = st.w[n0:n0+valid_n]
    return Tile(a, w, valid_m, valid_n)


class Trace:
    """Load static state once; verify the provenance and oracle of each selected step."""

    def __init__(self, trace_dir):
        self.root = Path(trace_dir)
        self.manifest = json.loads((self.root / "manifest.json").read_text(encoding="utf-8"))
        manifest = self.manifest
        require(manifest["schema_version"] == 1, "Unsupported trace schema")
        self.num_steps = manifest["steps_expected"]
        calls = manifest["calls"]
        require(type(self.num_steps) is int and self.num_steps > 0 and
                len(calls) == self.num_steps and
                all(record["flow_step"] == i for i, record in enumerate(calls)),
                "Incomplete or out-of-order denoising calls")
        require(type(manifest["generation_id"]) is int and manifest["generation_id"] >= 0,
                "Missing rollout generation")
        params = manifest["quantization"]
        require(params["method"] == "outlier" and 0 < params["outlier_ratio"] <= 1,
                "Expected the outlier quantization protocol")
        for name in ("a_interval", "w_interval", "o_interval"):
            require(np.isfinite(params[name]) and params[name] > 0, f"Invalid {name}")
        static = manifest["static"]
        self.n, self.k = static["weight_shape"]
        require(type(self.n) is int and self.n > 0 and type(self.k) is int and 1 <= self.k <= 768,
                "Expected weights [N,K] with N>0 and 1<=K<=768")
        shape = (self.n, self.k)
        data = _payload(self.root, static, "static.npz")
        packed = _array(data, "w4_packed", np.uint8, ((self.n*self.k + 1)//2,))
        self.weight = unpack_weight(packed, *shape)
        mask = _array(data, "w_protected", np.bool_, shape)
        require(not np.any(self.weight[mask]), "Static protected W4 entries must be zero")
        self.bias = (_array(data, "bias_i32", np.int32, (self.n,)) if "bias_i32" in data
                     else np.zeros(self.n, dtype=np.int32))
        self.m = calls[0]["activation_shape"][1]
        require(type(self.m) is int and self.m > 0 and
                all(call["activation_shape"] == [1, self.m, self.k] for call in calls),
                "Expected consistent batch-one [1,M,K] activations across steps")

    def iter_steps(self, selected=None):
        if selected is None:
            selected = range(self.num_steps)
        for i in selected:
            require(i in range(self.num_steps), f"Unknown flow step {i}")
            call = self.manifest["calls"][i]
            data = _payload(self.root, call, f"step_{i:03d}.npz")
            raw_types = {"bfloat16": np.uint16, "float16": np.float16,
                         "float32": np.float32, "float64": np.float64}
            require(call["raw_dtype"] in raw_types, f"Unexpected raw dtype for step {i}")
            shape = (1, self.m, self.k)
            raw = _array(data, "raw_input", raw_types[call["raw_dtype"]], shape)
            a = _array(data, "a8", np.int8, shape)[0]
            mask = _array(data, "a_protected", np.bool_, (self.k,))
            require(not a[:, mask].any(), f"Protected A8 entries must be zero in step {i}")
            if call["raw_dtype"] == "bfloat16":
                raw = (raw.astype(np.uint32) << 16).view(np.float32)
            values = raw[0].astype(np.float32, copy=True)
            require(np.isfinite(values).all(), f"Non-finite raw input in step {i}")
            values[:, mask] = 0
            scale = np.float32(self.manifest["quantization"]["a_interval"])
            # Scalar division can use a reciprocal multiply on CUDA.
            require(any(np.array_equal(np.rint(q).clip(-128, 127).astype(np.int8), a)
                        for q in (values / scale, values * (np.float32(1) / scale))),
                    f"Raw input, scale or channel mask disagrees with A8 in step {i}")
            normal = _array(data, "normal_i32", np.int32, (1, self.m, self.n))[0]
            w = self.weight.copy()
            w[:, mask] = 0
            # A8*W4*768 fits INT32. Promote before adding arbitrary captured bias.
            dot = a.astype(np.int32) @ w.astype(np.int32).T
            reconstructed = dot.astype(np.int64) + self.bias
            if not np.array_equal(reconstructed, normal):
                m, n = np.argwhere(reconstructed != normal)[0]
                raise ValueError(f"Step {i} output ({m},{n}): integer replay "
                                 f"{reconstructed[m,n]} != captured {normal[m,n]}")
            yield Step(i, a, w, normal)
