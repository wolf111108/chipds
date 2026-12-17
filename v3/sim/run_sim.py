#!/usr/bin/env python3
"""Generate deterministic stimulus & bit-exact golden vectors for v3_gemm_core and run VCS verification."""
from pathlib import Path
import random
import subprocess
import sys

REPO = Path(__file__).resolve().parents[2]
V3_DIR = REPO / "v3"
SIM_DIR = V3_DIR / "sim"
WORK_DIR = REPO / "build/v3_sim"

P, C = 10, 256


def pot_requant(acc: int, sh: int) -> int:
    if sh == 0:
        q = acc
    else:
        q = (acc + (1 << (sh - 1))) >> sh
    return max(-128, min(127, q))


def recip_lut(idx: int) -> int:
    num = 2130706432  # 127 * 2^15 * 512
    den = 513 + 2 * idx
    return (num + (den >> 1)) // den


def golden_softmax_row(row_vals: list[int], n_valid: int) -> list[int]:
    valid = row_vals[:n_valid]
    rmax = max(valid)
    s = 0
    for v in valid:
        diff = rmax - v
        if diff <= 15:
            s += 32768 >> diff
    msb = s.bit_length() - 1
    assert 15 <= msb <= 25, f"Unexpected msb={msb} for sum={s}"
    idx = (s >> (msb - 8)) & 0xFF
    recip = recip_lut(idx)
    out = [0] * 1024
    for i, v in enumerate(valid):
        diff = rmax - v
        if diff > 15:
            out[i] = 0
        else:
            sh = msb + diff
            if sh >= 23:
                out[i] = 0
            else:
                q = (recip + (1 << (sh - 1))) >> sh
                out[i] = min(127, q)
    return out


def pack_ia_windows(ia: list[list[int]], k_len: int) -> list[str]:
    """ia[p][k] -> 16-K windows, each 1280-bit hex (k0 in LSB, token 0 in low byte)."""
    lines = []
    for base in range(0, k_len, 16):
        word = 0
        for off in range(16):
            k = base + off
            for p in range(P):
                val = ia[p][k] & 0xFF
                word |= val << ((off * P + p) * 8)
        lines.append(f"{word:0320x}")
    return lines


def pack_w_rows(w: list[list[int]]) -> list[str]:
    """w[k][c] -> 1024-bit hex per K row (col 0 in low nibble)."""
    lines = []
    for row in w:
        word = 0
        for c in range(C):
            word |= (row[c] & 0xF) << (4 * c)
        lines.append(f"{word:0256x}")
    return lines


def gen_vectors(work: Path) -> None:
    work.mkdir(parents=True, exist_ok=True)
    rng = random.Random(20261211)

    # Test 1: Linear GEMM (M=10, K=64 across 2 K-tiles, N=256, PoT shift=6)
    k1 = 64
    ia1 = [[rng.randint(-64, 63) for _ in range(k1)] for _ in range(P)]
    # Inject some all-zero K columns to exercise BG zero skipping!
    for k in (5, 6, 19, 37, 50):
        for p in range(P):
            ia1[p][k] = 0
    w1 = [[rng.randint(-8, 7) for _ in range(C)] for _ in range(k1)]
    gold1 = []
    for p in range(P):
        for c in range(C):
            acc = sum(ia1[p][k] * w1[k][c] for k in range(k1))
            gold1.append(pot_requant(acc, 6))

    (work / "t1_ia.mem").write_text("\n".join(pack_ia_windows(ia1, k1)) + "\n")
    (work / "t1_w.mem").write_text("\n".join(pack_w_rows(w1)) + "\n")
    (work / "t1_gold.mem").write_text("\n".join(f"{v & 0xFF:02x}" for v in gold1) + "\n")

    # Test 2: QK + On-Chip Softmax (M=10, K=32, N=1024 = 4 col_tiles, N_valid=1018, PoT shift=5)
    k2 = 32
    ia2 = [[rng.randint(-40, 40) for _ in range(k2)] for _ in range(P)]
    for k in (3, 14, 27):
        for p in range(P):
            ia2[p][k] = 0
    w2_all = []
    qk_int8 = [[0] * 1024 for _ in range(P)]
    for ct in range(4):
        w_ct = [[rng.randint(-8, 7) for _ in range(C)] for _ in range(k2)]
        w2_all.extend(w_ct)
        for p in range(P):
            for c in range(C):
                acc = sum(ia2[p][k] * w_ct[k][c] for k in range(k2))
                qk_int8[p][ct * C + c] = pot_requant(acc, 5)

    gold2 = []
    for p in range(P):
        gold2.extend(golden_softmax_row(qk_int8[p], 1018))

    (work / "t2_ia.mem").write_text("\n".join(pack_ia_windows(ia2, k2)) + "\n")
    (work / "t2_w.mem").write_text("\n".join(pack_w_rows(w2_all)) + "\n")
    (work / "t2_gold.mem").write_text("\n".join(f"{v & 0xFF:02x}" for v in gold2) + "\n")


def main() -> None:
    gen_vectors(WORK_DIR)
    v2_rtl = [
        REPO / "v2/rtl/mm_tile_ram.sv",
        REPO / "v2/rtl/v2_pe_dsp.sv",
        REPO / "v2/rtl/v2_pe_acc.sv",
        REPO / "v2/rtl/v2_drain_enable_ff.sv",
    ]
    v3_rtl = [
        V3_DIR / "rtl/v3_weight_ram_paged.sv",
        V3_DIR / "rtl/v3_tile_frontend.sv",
        V3_DIR / "rtl/v3_pe_cluster.sv",
        V3_DIR / "rtl/v3_pe_array.sv",
        V3_DIR / "rtl/v3_row_drain.sv",
        V3_DIR / "rtl/v3_psum_accum_requant.sv",
        V3_DIR / "rtl/v3_int8_out_buf_softmax.sv",
        V3_DIR / "rtl/v3_gemm_core.sv",
        SIM_DIR / "tb_v3_gemm_core.sv",
    ]
    cmd = [
        "vcs", "-full64", "-sverilog", "-timescale=1ns/1ps",
        "+define+BG_PE_BEHAVIORAL",
        "+define+V2_SOFT16_PLANE",
        "+define+V2_ACC_SNAPSHOT",
        "+define+V2_ROW_ZERO_GATE",
        "-o", str(WORK_DIR / "simv"),
        *[str(p) for p in v2_rtl + v3_rtl],
    ]
    print("[VCS compile]", " ".join(cmd[:10]), "...")
    r1 = subprocess.run(cmd, cwd=WORK_DIR)
    if r1.returncode != 0:
        sys.exit(r1.returncode)
    print("[VCS run] ./simv")
    r2 = subprocess.run([str(WORK_DIR / "simv")], cwd=WORK_DIR)
    sys.exit(r2.returncode)


if __name__ == "__main__":
    main()
