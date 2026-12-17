#!/usr/bin/env python3
"""Benchmark v3_gemm_core on captured pi0.5 Block 9 (KV-INT4, 16 GB/s @ 200 MHz)
and compare cycle-for-cycle against archived v2 D3 (skip_l64_snapshot_reuse).
"""
import csv
from pathlib import Path
import subprocess
import sys

REPO = Path(__file__).resolve().parents[2]
V3_DIR = REPO / "v3"
VEC_ROOT = REPO / "outputs/2026-12-09_pi05_bw4-bw8-saif-power-10x256/kv_int4_vectors"
V2_GROUPS_CSV = REPO / "experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/kv_int4/vcs_rtl/groups.csv"
V2_OPS_CSV = REPO / "experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/kv_int4/vcs_rtl/operators.csv"
WORK = REPO / "build/v3_pi05_bench"


def compile_v3(simv: Path) -> None:
    WORK.mkdir(parents=True, exist_ok=True)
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
        V3_DIR / "sim/tb_v3_pi05_stream.sv",
    ]
    cmd = [
        "vcs", "-full64", "-sverilog", "-timescale=1ns/1ps",
        "+define+BG_PE_BEHAVIORAL",
        "+define+V2_SOFT16_PLANE",
        "+define+V2_ACC_SNAPSHOT",
        "+define+V2_ROW_ZERO_GATE",
        "-o", str(simv),
        *[str(p) for p in v2_rtl + v3_rtl],
    ]
    r = subprocess.run(cmd, cwd=WORK, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout[-2000:])
        print(r.stderr[-2000:])
        sys.exit(r.returncode)


def run_group(simv: Path, op: str, k: int, tiles: int, reuse: int, issues: int, softmax: int) -> dict:
    vec_dir = VEC_ROOT / op / f"k{k}"
    wname = "resident_w.mem" if reuse > 1 else "weight.mem"
    qk4 = 1 if (op == "qk" and reuse > 1) else 0
    cmd = [
        str(simv),
        f"+tiles={tiles}", "+skip=1", f"+issues={issues}",
        f"+k={k}", "+gbps=16", f"+reuse_tiles={reuse}",
        f"+softmax={softmax}", f"+qk_resident_4col={qk4}",
        f"+weight_file={wname}",
    ]
    r = subprocess.run(cmd, cwd=vec_dir, capture_output=True, text=True)
    if r.returncode != 0 or "V3_BW_PASS" not in r.stdout:
        print(f"FAILED {op} k={k} sm={softmax}:\n{r.stdout}\n{r.stderr}")
        sys.exit(1)
    parts = [int(x) for x in (vec_dir / "v3_metrics.txt").read_text().strip().split()]
    return dict(
        cycles=parts[0], issues=parts[1], bypass_beats=parts[2],
        sm_beats=parts[3], sm_runs=parts[4], sm_cycles=parts[5],
    )


def main() -> None:
    simv = WORK / "simv"
    print("[1/2] Compiling v3_gemm_core in VCS...")
    compile_v3(simv)

    v2_groups = [r for r in csv.DictReader(V2_GROUPS_CSV.open())
                 if r["profile"] == "skip_l64_snapshot_reuse"]
    v2_ops = {r["operator"]: r for r in csv.DictReader(V2_OPS_CSV.open())
              if r["profile"] == "skip_l64_snapshot_reuse"}

    print("[2/2] Replaying all 11 captured pi0.5 Block 9 groups @ 16 GB/s (200 MHz)...")
    op_v3_gemm = {}
    op_v3_e2e = {}
    op_sm_cyc = {}
    for g in v2_groups:
        op = g["operator"]
        k = int(g["k"])
        tiles = int(g["tiles"])
        reuse = int(g["reuse_tiles"])
        issues = int(g["issues"])
        v2_cyc = int(g["cycles"])

        res_gemm = run_group(simv, op, k, tiles, reuse, issues, softmax=0)
        op_v3_gemm[op] = op_v3_gemm.get(op, 0) + res_gemm["cycles"]

        if op == "qk":
            res_sm = run_group(simv, op, k, tiles, reuse, issues, softmax=1)
            op_v3_e2e[op] = op_v3_e2e.get(op, 0) + res_sm["cycles"]
            op_sm_cyc[op] = op_sm_cyc.get(op, 0) + res_sm["sm_cycles"]
            print(f"  {op:13s} k={k:3d}: v2={v2_cyc:7d} | v3_gemm={res_gemm['cycles']:7d} ({res_gemm['cycles']-v2_cyc:+6d}) | "
                  f"v3_with_SM={res_sm['cycles']:7d} (+{res_sm['cycles']-res_gemm['cycles']} cyc for {res_sm['sm_runs']} SM runs)")
        else:
            op_v3_e2e[op] = op_v3_e2e.get(op, 0) + res_gemm["cycles"]
            op_sm_cyc[op] = 0
            print(f"  {op:13s} k={k:3d}: v2={v2_cyc:7d} | v3_gemm={res_gemm['cycles']:7d} ({res_gemm['cycles']-v2_cyc:+6d})")

    print("\n=== Per-Operator Summary (pi0.5 Block 9, KV-INT4, 16 GB/s @ 200 MHz) ===")
    tot_macs = tot_v2 = tot_v3_g = tot_v3_e = 0
    for op in ("qkv_proj", "qk", "pv", "o_proj", "gate_up_proj", "down_proj"):
        r = v2_ops[op]
        macs = int(r["logical_macs"])
        c_v2 = int(r["op_cycles"])
        c_g = op_v3_gemm[op]
        c_e = op_v3_e2e[op]
        g_v2 = 2.0 * macs / (c_v2 * 5.0)
        g_v3g = 2.0 * macs / (c_g * 5.0)
        g_v3e = 2.0 * macs / (c_e * 5.0)
        tot_macs += macs; tot_v2 += c_v2; tot_v3_g += c_g; tot_v3_e += c_e
        print(f"  {op:13s} | v2: {c_v2:7d} cyc ({g_v2:7.2f} GOPS) | "
              f"v3 GEMM: {c_g:7d} cyc ({g_v3g:7.2f} GOPS, {100*(g_v3g/g_v2-1):+.2f}%) | "
              f"v3+SM: {c_e:7d} cyc ({g_v3e:7.2f} GOPS, {100*(g_v3e/g_v2-1):+.2f}%)")

    blk_v2 = 2.0 * tot_macs / (tot_v2 * 5.0)
    blk_v3g = 2.0 * tot_macs / (tot_v3_g * 5.0)
    blk_v3e = 2.0 * tot_macs / (tot_v3_e * 5.0)
    print("\n=== Whole-Block 9 Summary (1,073,561,600 MACs, 16 GB/s @ 200 MHz) ===")
    print(f"  v2 D3 (baseline)       : {tot_v2:7d} cyc | {tot_v2*5e-6:.4f} ms | {blk_v2:.2f} GOPS")
    print(f"  v3 (GEMM + PoT INT8)   : {tot_v3_g:7d} cyc | {tot_v3_g*5e-6:.4f} ms | {blk_v3g:.2f} GOPS ({100*(blk_v3g/blk_v2-1):+.2f}%)")
    print(f"  v3 (+ On-Chip Softmax) : {tot_v3_e:7d} cyc | {tot_v3_e*5e-6:.4f} ms | {blk_v3e:.2f} GOPS ({100*(blk_v3e/blk_v2-1):+.2f}%)")


if __name__ == "__main__":
    main()
