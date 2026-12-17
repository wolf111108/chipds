#!/usr/bin/env python3
"""Run full V3 Fig. 7 VCS RTL throughput experiments:
  - Panel (a): 17-point (10%--90%, step 5%) x 3-BW (4, 8, 16 GB/s) x D1/D2/D3 = 153 runs
  - Panel (b): Captured pi0.5 Block 9 x 7-BW (2, 4, 8, 12, 16, 24, 32 GB/s) x D1/D2/D3
               (11 sub-ops each, with on-chip ping-pong Softmax enabled on QK) = 231 runs
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor, as_completed
import csv
import json
from pathlib import Path
import re
import subprocess
import sys

REPO = Path(__file__).resolve().parents[2]
V3_DIR = REPO / "v3"
OUT_DIR = REPO / "outputs/v3_fig7"
BUILD_DIR = REPO / "build/v3_fig7_rtl"

P1_VEC_ROOT = REPO / "outputs/2026-12-07_pi05_17pt-sparsity-sweep-10x256/vectors"
B9_VEC_ROOT = REPO / "outputs/2026-12-09_pi05_bw4-bw8-saif-power-10x256/kv_int4_vectors"
V2_GROUPS_CSV = REPO / "experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/kv_int4/vcs_rtl/groups.csv"
V2_OPS_CSV = REPO / "experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/kv_int4/vcs_rtl/operators.csv"

CLK_NS = 5.0
P1_MACS = 50 * 720 * 2048  # 73,728,000
B9_MACS = 1_073_561_600

PASS_RE = re.compile(
    r"V3_BW_PASS\s+cycles=(\d+)\s+issues=(\d+)\s+bypass_beats=(\d+)\s+"
    r"sm_beats=(\d+)\s+sm_runs=(\d+)\s+sm_cycles=(\d+)"
)


def compile_v3(simv: Path, snapshot: bool, row_zero_gate: bool) -> None:
    simv.parent.mkdir(parents=True, exist_ok=True)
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
    defs = ["+define+BG_PE_BEHAVIORAL", "+define+V2_SOFT16_PLANE"]
    if snapshot:
        defs.append("+define+V2_ACC_SNAPSHOT")
    if row_zero_gate:
        defs.append("+define+V2_ROW_ZERO_GATE")
    cmd = [
        "vcs", "-full64", "-sverilog", "-timescale=1ns/1ps",
        *defs,
        "-o", str(simv),
        *[str(p) for p in v2_rtl + v3_rtl],
    ]
    r = subprocess.run(cmd, cwd=simv.parent, capture_output=True, text=True)
    if r.returncode != 0:
        print(f"VCS compile failed for {simv}:\n{r.stdout[-2000:]}\n{r.stderr[-2000:]}")
        sys.exit(r.returncode)


def run_one(simv: Path, act_file: Path, weight_file: Path, *,
            tiles: int, skip: int, issues: int, k: int, gbps: int,
            reuse_tiles: int, softmax: int, qk_resident_4col: int = 0) -> dict:
    cmd = [
        str(simv),
        f"+tiles={tiles}",
        f"+skip={skip}",
        f"+issues={issues}",
        f"+k={k}",
        f"+gbps={gbps}",
        f"+reuse_tiles={reuse_tiles}",
        f"+softmax={softmax}",
        f"+qk_resident_4col={qk_resident_4col}",
        f"+act_file={act_file}",
        f"+weight_file={weight_file}",
        "+no_metrics_file=1",
    ]
    r = subprocess.run(cmd, capture_output=True, text=True)
    m = PASS_RE.search(r.stdout)
    if r.returncode != 0 or not m:
        raise RuntimeError(f"VCS run failed: {' '.join(cmd)}\n{r.stdout[-1000:]}\n{r.stderr[-1000:]}")
    return dict(
        cycles=int(m.group(1)),
        issues=int(m.group(2)),
        bypass_beats=int(m.group(3)),
        sm_beats=int(m.group(4)),
        sm_runs=int(m.group(5)),
        sm_cycles=int(m.group(6)),
    )


def save_csv(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if not rows:
        return
    with path.open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)


def run_panel_a(simv_serial: Path, simv_snap: Path) -> None:
    print("\n=== [Panel a] Running 17-point x 3-BW x 3-Profile (153 V3 VCS runs) ===", flush=True)
    jobs = []
    for bw in (4, 8, 16):
        for pct in range(10, 91, 5):
            pdir = P1_VEC_ROOT / f"bg{pct:02d}"
            meta = json.loads((pdir / "meta.json").read_text())
            for prof, simv, skip, reuse, wname in (
                ("D1_dense_l64", simv_serial, 0, 1, "weight.mem"),
                ("D2_skip_l64", simv_serial, 1, 1, "weight.mem"),
                ("D3_skip_snapshot_reuse", simv_snap, 1, 5, "resident_w.mem"),
            ):
                expect = meta["skip_issues"] if skip else meta["dense_issues"]
                jobs.append((bw, pct, prof, simv, pdir / "act.mem", pdir / wname,
                             meta["tiles"], skip, expect, meta["k"], reuse))

    results = {}
    with ThreadPoolExecutor(max_workers=16) as ex:
        futs = {
            ex.submit(run_one, j[3], j[4], j[5],
                      tiles=j[6], skip=j[7], issues=j[8], k=j[9], gbps=j[0],
                      reuse_tiles=j[10], softmax=0): j
            for j in jobs
        }
        done = 0
        for fut in as_completed(futs):
            j = futs[fut]
            res = fut.result()
            results[(j[0], j[1], j[2])] = res
            done += 1
            if done % 30 == 0 or done == len(jobs):
                print(f"  Panel (a) progress: {done}/{len(jobs)}", flush=True)

    raw_rows = []
    pivot_rows = []
    for bw in (4, 8, 16):
        for pct in range(10, 91, 5):
            gops = {}
            for prof in ("D1_dense_l64", "D2_skip_l64", "D3_skip_snapshot_reuse"):
                res = results[(bw, pct, prof)]
                g = 2.0 * P1_MACS / (res["cycles"] * CLK_NS)
                gops[prof] = g
                raw_rows.append(dict(
                    gbps=bw, bg_pct=pct, profile=prof,
                    cycles=res["cycles"], latency_ms=round(res["cycles"] * CLK_NS * 1e-6, 6),
                    issues=res["issues"], gops=round(g, 4),
                ))
            pivot_rows.append(dict(
                gbps=bw, bg_pct=pct,
                D1_dense_gops=round(gops["D1_dense_l64"], 4),
                D2_skip_gops=round(gops["D2_skip_l64"], 4),
                D3_full_gops=round(gops["D3_skip_snapshot_reuse"], 4),
                D2_speedup=round(gops["D2_skip_l64"] / gops["D1_dense_l64"], 4),
                D3_speedup=round(gops["D3_skip_snapshot_reuse"] / gops["D1_dense_l64"], 4),
            ))
    save_csv(OUT_DIR / "panel_a_metrics.csv", raw_rows)
    save_csv(OUT_DIR / "panel_a_multibw_pivot.csv", pivot_rows)
    print("  Panel (a) endpoints (90% sparsity):")
    for r in pivot_rows:
        if r["bg_pct"] == 90:
            print(f"    {r['gbps']:2d} GB/s: D1={r['D1_dense_gops']:.2f}, D2={r['D2_skip_gops']:.2f}, D3={r['D3_full_gops']:.2f} GOPS")


def run_panel_b(simv_serial: Path, simv_snap: Path) -> None:
    print("\n=== [Panel b] Running pi0.5 Block 9 x 7-BW x D1/D2/D3 (231 V3 VCS runs, Softmax on QK) ===", flush=True)
    v2_groups_all = list(csv.DictReader(V2_GROUPS_CSV.open()))
    prof_map = [
        ("D1", "dense_l64", simv_serial, 0, False),
        ("D2", "skip_l64", simv_serial, 1, False),
        ("D3", "skip_l64_snapshot_reuse", simv_snap, 1, True),
    ]
    bws = (2, 4, 8, 12, 16, 24, 32)
    jobs = []
    for bw in bws:
        for short_p, v2_prof, simv, skip, is_d3 in prof_map:
            sub_groups = [g for g in v2_groups_all if g["profile"] == v2_prof]
            for g in sub_groups:
                op = g["operator"]
                k = int(g["k"])
                tiles = int(g["tiles"])
                reuse = int(g["reuse_tiles"])
                issues = int(g["issues"])
                vdir = B9_VEC_ROOT / op / f"k{k}"
                sm = 1 if op == "qk" else 0
                wname = "resident_w.mem" if reuse > 1 else "weight.mem"
                qk4 = 1 if (op == "qk" and reuse > 1) else 0
                jobs.append((bw, short_p, op, k, simv, vdir / "act.mem", vdir / wname,
                             tiles, skip, issues, reuse, sm, qk4))

    results = {}
    with ThreadPoolExecutor(max_workers=16) as ex:
        futs = {
            ex.submit(run_one, j[4], j[5], j[6],
                      tiles=j[7], skip=j[8], issues=j[9], k=j[3], gbps=j[0],
                      reuse_tiles=j[10], softmax=j[11], qk_resident_4col=j[12]): j
            for j in jobs
        }
        done = 0
        for fut in as_completed(futs):
            j = futs[fut]
            res = fut.result()
            results[(j[0], j[1], j[2], j[3])] = res
            done += 1
            if done % 40 == 0 or done == len(jobs):
                print(f"  Panel (b) progress: {done}/{len(jobs)}", flush=True)

    group_rows = []
    pivot_rows = []
    for bw in bws:
        tot_cyc = {}
        for short_p, v2_prof, _, _, _ in prof_map:
            sub_groups = [g for g in v2_groups_all if g["profile"] == v2_prof]
            s_cyc = 0
            for g in sub_groups:
                op, k = g["operator"], int(g["k"])
                res = results[(bw, short_p, op, k)]
                s_cyc += res["cycles"]
                group_rows.append(dict(
                    gbps=bw, design=short_p, operator=op, k=k,
                    tiles=int(g["tiles"]), reuse_tiles=int(g["reuse_tiles"]),
                    softmax=1 if op == "qk" else 0,
                    cycles=res["cycles"], issues=res["issues"],
                    sm_runs=res["sm_runs"], sm_cycles=res["sm_cycles"],
                ))
            tot_cyc[short_p] = s_cyc
        d1_g = 2.0 * B9_MACS / (tot_cyc["D1"] * CLK_NS)
        d2_g = 2.0 * B9_MACS / (tot_cyc["D2"] * CLK_NS)
        d3_g = 2.0 * B9_MACS / (tot_cyc["D3"] * CLK_NS)
        pivot_rows.append(dict(
            gbps=bw,
            D1_cycles=tot_cyc["D1"], D1_ms=round(tot_cyc["D1"] * CLK_NS * 1e-6, 4), D1_gops=round(d1_g, 4),
            D2_cycles=tot_cyc["D2"], D2_ms=round(tot_cyc["D2"] * CLK_NS * 1e-6, 4), D2_gops=round(d2_g, 4),
            D3_cycles=tot_cyc["D3"], D3_ms=round(tot_cyc["D3"] * CLK_NS * 1e-6, 4), D3_gops=round(d3_g, 4),
            D3_vs_D1=round(d3_g / d1_g, 4), D3_vs_D2=round(d3_g / d2_g, 4),
        ))
        print(f"  {bw:2d} GB/s: D1={d1_g:6.2f} GOPS ({tot_cyc['D1']*CLK_NS*1e-6:.3f} ms) | "
              f"D2={d2_g:6.2f} GOPS ({tot_cyc['D2']*CLK_NS*1e-6:.3f} ms) | "
              f"D3={d3_g:6.2f} GOPS ({tot_cyc['D3']*CLK_NS*1e-6:.3f} ms)")

    save_csv(OUT_DIR / "panel_b_groups.csv", group_rows)
    save_csv(OUT_DIR / "panel_b_bw_pivot.csv", pivot_rows)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    simv_serial = BUILD_DIR / "serial/simv"
    simv_snap = BUILD_DIR / "snapshot/simv"
    print("[Compile] Building V3 serial (D1/D2) and snapshot+gate (D3) VCS executables...", flush=True)
    compile_v3(simv_serial, snapshot=False, row_zero_gate=False)
    compile_v3(simv_snap, snapshot=True, row_zero_gate=True)
    run_panel_a(simv_serial, simv_snap)
    run_panel_b(simv_serial, simv_snap)
    print("\nV3_FIG7_RTL_DONE", flush=True)


if __name__ == "__main__":
    main()
