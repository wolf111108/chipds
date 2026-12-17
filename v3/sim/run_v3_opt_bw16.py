#!/usr/bin/env python3
"""Evaluate optimized 200-MHz-closed V3 (sec 5.1 + 5.2 + 5.3 + 4.1/4.2 + sec 3 fixes)
on captured pi0.5 Block 9 (KV-INT4, 16 GB/s @ 200 MHz) for D1, D2, and D3:
  1) Exact full-trace VCS RTL throughput (33 sub-op runs)
  2) Post-route gate-level SAIF power, energy & EDAP (exact_differential matching v2, 53 jobs)
  3) Module-level dynamic energy breakdown for D3 (PE Array, Frontend/Weight RAM, Psum, Drain, Softmax)
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor, as_completed
import csv
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import threading

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "v2/sim/soft16"))
from saif_power_lib import prefix_issues  # noqa: E402

V3_DIR = REPO / "v3"
ROUTE_ROOT = REPO / "outputs/v3_opt_route"
OUT_ROOT = REPO / "outputs/v3_opt_bw16"
B9_VEC_ROOT = REPO / "outputs/2026-12-09_pi05_bw4-bw8-saif-power-10x256/kv_int4_vectors"
V2_GROUPS_CSV = REPO / "experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/kv_int4/vcs_rtl/groups.csv"

CLK_NS = 5.0
B9_MACS = 1_073_561_600
DSP_LUT_WEIGHT = 72
FULL_CYCLE_LIMIT = 50_000
RATE_GBPS = 16

PASS_RE = re.compile(
    r"V3_BW_PASS\s+cycles=(\d+)\s+issues=(\d+)\s+bypass_beats=(\d+)\s+"
    r"sm_beats=(\d+)\s+sm_runs=(\d+)\s+sm_cycles=(\d+)"
)


def parse_routed_area(hier_rpt: Path) -> tuple[int, int, int]:
    for line in hier_rpt.read_text().splitlines():
        if "| v3_gemm_core " in line and "(top)" in line:
            cols = [c.strip() for c in line.split("|") if c.strip()]
            return int(cols[2]), int(cols[6]), int(cols[9])  # LUT, FF, DSP
    raise ValueError(f"Could not parse v3_gemm_core area from {hier_rpt}")


def parse_hier_power(power_rpt: Path) -> dict[str, float]:
    out = dict(pe=0.0, frontend=0.0, w_ram=0.0, psum=0.0, drain=0.0, softmax=0.0)
    txt = power_rpt.read_text()
    for key, pat in (
        ("pe", r"^\s*\|\s*u_pe_array\s*\|\s*([0-9.]+)\s*\|"),
        ("frontend", r"^\s*\|\s*u_frontend\s*\|\s*([0-9.]+)\s*\|"),
        ("psum", r"^\s*\|\s*u_psum_accum_requant\s*\|\s*([0-9.]+)\s*\|"),
        ("drain", r"^\s*\|\s*u_row_drain\s*\|\s*([0-9.]+)\s*\|"),
        ("softmax", r"^\s*\|\s*u_int8_out_buf_softmax\s*\|\s*([0-9.]+)\s*\|"),
    ):
        m = re.search(pat, txt, re.M)
        if m:
            out[key] = float(m.group(1))
    # Sum all 8 weight RAM groups inside u_frontend
    w_sum = 0.0
    for m in re.finditer(r"^\s*\|\s*g_w_pipeline\.g_weight_group\[\d+\]\.u_mm_tile_ram_weight\s*\|\s*([0-9.]+)\s*\|", txt, re.M):
        w_sum += float(m.group(1))
    out["w_ram"] = w_sum
    return out


def compile_rtl(mode: str, work_root: Path) -> Path:
    work = work_root / mode
    work.mkdir(parents=True, exist_ok=True)
    exe = work / "simv_rtl"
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
    if mode == "snapshot_rzg":
        defs += ["+define+V2_ACC_SNAPSHOT", "+define+V2_ROW_ZERO_GATE"]
    cmd = ["vcs", "-full64", "-sverilog", "-timescale=1ns/1ps", *defs, "-o", str(exe),
           *[str(p) for p in v2_rtl + v3_rtl]]
    r = subprocess.run(cmd, cwd=work, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"RTL compile failed ({mode}):\n{r.stdout[-1500:]}\n{r.stderr[-1500:]}")
    return exe


def compile_gate(mode: str, funcsim_v: Path, vivado_root: Path, work_root: Path) -> Path:
    work = work_root / mode
    work.mkdir(parents=True, exist_ok=True)
    exe = work / "simv_gate"
    if (work / "compiled.ok").is_file() and exe.is_file():
        return exe
    glbl = vivado_root / "data/verilog/src/glbl.v"
    unisims = vivado_root / "data/verilog/src/unisims"
    unimacro = vivado_root / "data/verilog/src/unimacro"
    retarget = vivado_root / "data/verilog/src/retarget"
    cmd = [
        "vcs", "-full64", "-sverilog", "+vcs+lic+wait", "-j8",
        "-timescale=1ns/1ps",
        "-top", "tb_v3_pi05_stream", "-top", "glbl", "-top", "v3_saif_mon",
        "-y", str(unisims), "-y", str(unimacro), "-y", str(retarget), "+libext+.v",
        str(glbl), str(funcsim_v),
        str(V3_DIR / "sim/tb_v3_pi05_stream.sv"),
        str(V3_DIR / "sim/v3_saif_mon.sv"),
        "-o", str(exe),
    ]
    r = subprocess.run(cmd, cwd=work, capture_output=True, text=True)
    (work / "compile_gate.log").write_text(r.stdout + "\n" + r.stderr)
    if r.returncode != 0:
        raise RuntimeError(f"Gate compile failed ({mode}):\n{r.stdout[-1500:]}\n{r.stderr[-1500:]}")
    (work / "compiled.ok").touch()
    return exe


def run_rtl_one(exe: Path, vdir: Path, tiles: int, skip: int, issues: int, k: int,
                reuse: int, sm: int, qk4: int) -> dict:
    wname = "resident_w.mem" if reuse > 1 else "weight.mem"
    cmd = [
        str(exe), f"+tiles={tiles}", f"+skip={skip}", f"+issues={issues}",
        f"+k={k}", f"+gbps={RATE_GBPS}", f"+reuse_tiles={reuse}",
        f"+softmax={sm}", f"+qk_resident_4col={qk4}",
        f"+act_file={vdir / 'act.mem'}", f"+weight_file={vdir / wname}",
        "+no_metrics_file=1",
    ]
    r = subprocess.run(cmd, capture_output=True, text=True)
    m = PASS_RE.search(r.stdout)
    if r.returncode != 0 or not m:
        raise RuntimeError(f"RTL failed: {' '.join(cmd)}\n{r.stdout[-800:]}\n{r.stderr[-800:]}")
    return dict(cycles=int(m.group(1)), issues=int(m.group(2)),
                bypass_beats=int(m.group(3)), sm_beats=int(m.group(4)),
                sm_runs=int(m.group(5)), sm_cycles=int(m.group(6)))


def run_gate_slice(task: dict, gate_exes: dict[str, Path], dcps: dict[str, Path],
                   vivado_bin: Path, shm_root: Path, vivado_sem: threading.Semaphore) -> dict:
    dest: Path = task["dest"]
    done_file = dest / "done.json"
    if done_file.is_file():
        return json.loads(done_file.read_text())
    dest.mkdir(parents=True, exist_ok=True)

    mode = task["mode"]
    exe = gate_exes[mode]
    dcp = dcps[mode]
    vdir: Path = task["vec_dir"]
    st = task["sim_tiles"]
    if st == task["tiles"]:
        sim_issues = task["issues"]
    elif task["qk4"]:
        # qk_resident_4col runs st/4 M-groups x 4 col-tiles (each M-group repeated 4x)
        sim_issues = 4 * prefix_issues(vdir / "act.mem", task["k"], st // 4, task["skip"], p=10)
    else:
        sim_issues = prefix_issues(vdir / "act.mem", task["k"], st, task["skip"], p=10)

    wname = "resident_w.mem" if task["reuse"] > 1 else "weight.mem"
    scratch = Path(tempfile.mkdtemp(prefix=f"v3opt_{task['id']}_", dir=shm_root))
    saif_path = scratch / "core.saif"
    sub_env = dict(os.environ, TMPDIR=str(scratch))
    try:
        cmd = [
            str(exe), "+vcs+lic+wait",
            f"+tiles={st}", f"+skip={task['skip']}", f"+issues={sim_issues}",
            f"+k={task['k']}", f"+gbps={RATE_GBPS}", f"+reuse_tiles={task['reuse']}",
            f"+softmax={task['softmax']}", f"+qk_resident_4col={task['qk4']}",
            f"+act_file={vdir / 'act.mem'}", f"+weight_file={vdir / wname}",
            "+no_metrics_file=1", f"+saif_out={saif_path}",
        ]
        r = subprocess.run(cmd, cwd=scratch, capture_output=True, text=True, env=sub_env)
        (dest / "gate_sim.log").write_text(r.stdout + "\n" + r.stderr)
        m = PASS_RE.search(r.stdout)
        if r.returncode != 0 or not m or not saif_path.is_file() or saif_path.stat().st_size == 0:
            raise RuntimeError(f"Gate sim failed ({task['id']}):\n{r.stdout[-1000:]}\n{r.stderr[-1000:]}")
        sim_cycles = int(m.group(1))
        with vivado_sem:
            vr = subprocess.run(
                [str(vivado_bin), "-mode", "batch", "-nojournal",
                 "-log", str(dest / "vivado_power.log"),
                 "-source", str(V3_DIR / "impl/v3_power.tcl"),
                 "-tclargs", str(dcp), str(saif_path), str(dest)],
                cwd=scratch, capture_output=True, text=True, env=sub_env,
            )
            if vr.returncode != 0 or not (dest / "summary.json").is_file():
                raise RuntimeError(f"Vivado power failed ({task['id']}):\n{vr.stdout[-1200:]}\n{vr.stderr[-1200:]}")
    finally:
        shutil.rmtree(scratch, ignore_errors=True)

    summ = json.loads((dest / "summary.json").read_text())
    hier_w = parse_hier_power(dest / "power.rpt")
    res = dict(
        id=task["id"], design=task["design"], operator=task["operator"], k=task["k"],
        tag=task["tag"], sim_tiles=st, sim_cycles=sim_cycles,
        core_dynamic_w=float(summ["core_dynamic_w"]),
        match_pct=float(summ["match_pct"]),
        hier_w=hier_w,
    )
    done_file.write_text(json.dumps(res, indent=2))
    return res


def save_csv(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if not rows:
        return
    with path.open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)


def main() -> None:
    OUT_ROOT.mkdir(parents=True, exist_ok=True)
    shm_root = Path("/dev/shm") if Path("/dev/shm").is_dir() else Path("/tmp")
    for p in shm_root.glob("v3opt_*"):
        shutil.rmtree(p, ignore_errors=True)

    vivado_root = Path(os.environ["XILINX_VIVADO"])
    vivado_bin = vivado_root / "bin/vivado"
    dcps = {
        "serial": ROUTE_ROOT / "serial/v3_gemm_core_routed.dcp",
        "snapshot_rzg": ROUTE_ROOT / "snapshot_rzg/v3_gemm_core_routed.dcp",
    }
    funcsims = {
        "serial": ROUTE_ROOT / "serial/v3_gemm_core_funcsim.v",
        "snapshot_rzg": ROUTE_ROOT / "snapshot_rzg/v3_gemm_core_funcsim.v",
    }
    area_map = {
        "D1": parse_routed_area(ROUTE_ROOT / "serial/routed_hierarchy.rpt"),
        "D2": parse_routed_area(ROUTE_ROOT / "serial/routed_hierarchy.rpt"),
        "D3": parse_routed_area(ROUTE_ROOT / "snapshot_rzg/routed_hierarchy.rpt"),
    }
    print(f"[Area] Optimized V3 routed (LUT, FF, DSP): {area_map}", flush=True)

    # 1. Exact full-trace RTL sweep @ 16 GB/s
    print("[1/3] Compiling & running optimized V3 RTL @ 16 GB/s (33 sub-ops)...", flush=True)
    rtl_exes = {
        "serial": compile_rtl("serial", OUT_ROOT / "compile_rtl"),
        "snapshot_rzg": compile_rtl("snapshot_rzg", OUT_ROOT / "compile_rtl"),
    }
    v2_groups_all = list(csv.DictReader(V2_GROUPS_CSV.open()))
    prof_map = [
        ("D1", "dense_l64", "serial", 0),
        ("D2", "skip_l64", "serial", 1),
        ("D3", "skip_l64_snapshot_reuse", "snapshot_rzg", 1),
    ]
    rtl_jobs = []
    for design, v2_prof, mode, skip in prof_map:
        for g in (r for r in v2_groups_all if r["profile"] == v2_prof):
            op, k = g["operator"], int(g["k"])
            tiles, reuse, issues = int(g["tiles"]), int(g["reuse_tiles"]), int(g["issues"])
            sm = 1 if op == "qk" else 0
            qk4 = 1 if (op == "qk" and reuse > 1) else 0
            rtl_jobs.append((design, mode, op, k, tiles, reuse, issues, skip, sm, qk4))

    rtl_res = {}
    with ThreadPoolExecutor(max_workers=16) as ex:
        futs = {
            ex.submit(run_rtl_one, rtl_exes[j[1]], B9_VEC_ROOT / j[2] / f"k{j[3]}",
                      j[4], j[7], j[6], j[3], j[5], j[8], j[9]): j
            for j in rtl_jobs
        }
        for fut in as_completed(futs):
            j = futs[fut]
            rtl_res[(j[0], j[2], j[3])] = fut.result()

    for design in ("D1", "D2", "D3"):
        c = sum(rtl_res[(design, j[2], j[3])]["cycles"] for j in rtl_jobs if j[0] == design)
        print(f"  RTL 16 GB/s {design}: {c:7d} cyc | {c*CLK_NS*1e-6:.4f} ms | {2.0*B9_MACS/(c*CLK_NS):.2f} GOPS", flush=True)

    # 2. Compile gate-level binaries & schedule exact_differential SAIF jobs
    print("[2/3] Compiling optimized V3 gate-level VCS binaries...", flush=True)
    gate_exes = {
        "serial": compile_gate("serial", funcsims["serial"], vivado_root, OUT_ROOT / "compile_gate"),
        "snapshot_rzg": compile_gate("snapshot_rzg", funcsims["snapshot_rzg"], vivado_root, OUT_ROOT / "compile_gate"),
    }

    slice_tasks = []
    slice_plan = {}
    for design, mode, op, k, tiles, reuse, issues, skip, sm, qk4 in rtl_jobs:
        fcyc = rtl_res[(design, op, k)]["cycles"]
        vdir = B9_VEC_ROOT / op / f"k{k}"
        if fcyc <= FULL_CYCLE_LIMIT:
            specs = [("full", tiles)]
        elif reuse == 1:
            specs = [("short", 4), ("long", 12)]
        elif qk4:
            # 40 M-groups x 4 col-tiles = 160 tiles -> diff(40, 80) = 10 vs 20 M-groups
            specs = [("short", 40), ("long", 80)]
        else:
            specs = [("short", 2 * reuse), ("long", 4 * reuse)]
        slice_plan[(design, op, k)] = specs
        for tag, st in specs:
            tid = f"{design}_{op}_k{k}_{tag}{st}"
            slice_tasks.append(dict(
                id=tid, design=design, mode=mode, operator=op, k=k,
                tiles=tiles, sim_tiles=st, tag=tag, reuse=reuse, issues=issues,
                skip=skip, softmax=sm, qk4=qk4, vec_dir=vdir,
                dest=OUT_ROOT / "saif" / design / f"{op}_k{k}_{tag}{st}",
            ))

    print(f"[3/3] Executing {len(slice_tasks)} optimized V3 gate-level SAIF jobs @ 16 GB/s (16 VCS / 8 Vivado)...", flush=True)
    vivado_sem = threading.Semaphore(8)
    slice_out = {}
    with ThreadPoolExecutor(max_workers=16) as ex:
        futs = {ex.submit(run_gate_slice, t, gate_exes, dcps, vivado_bin, shm_root, vivado_sem): t for t in slice_tasks}
        done = 0
        for fut in as_completed(futs):
            res = fut.result()
            slice_out[(res["design"], res["operator"], res["k"], res["tag"])] = res
            done += 1
            if done % 6 == 0 or done == len(slice_tasks):
                print(f"  SAIF progress: {done}/{len(slice_tasks)} (last={res['id']} {res['core_dynamic_w']:.3f}W match={res['match_pct']:.1f}%)", flush=True)

    # Aggregate with exact_differential + module-level breakdown
    group_rows = []
    hier_totals = {d: {k_: 0.0 for k_ in ("pe", "frontend", "w_ram", "psum", "drain", "softmax")} for d in ("D1", "D2", "D3")}
    for design, mode, op, k, tiles, reuse, issues, skip, sm, qk4 in rtl_jobs:
        fcyc = rtl_res[(design, op, k)]["cycles"]
        t_full_us = fcyc * CLK_NS / 1000.0
        specs = slice_plan[(design, op, k)]
        if len(specs) == 1:
            r0 = slice_out[(design, op, k, "full")]
            w_mean = r0["core_dynamic_w"]
            e_full_uj = w_mean * t_full_us
            method, slbl, mp = "full", f"full_{tiles}", r0["match_pct"]
            for hk in hier_totals[design]:
                hier_totals[design][hk] += r0["hier_w"][hk] * t_full_us / 1000.0
        else:
            rs = slice_out[(design, op, k, "short")]
            rl = slice_out[(design, op, k, "long")]
            ts_us = rs["sim_cycles"] * CLK_NS / 1000.0
            tl_us = rl["sim_cycles"] * CLK_NS / 1000.0
            es_uj = rs["core_dynamic_w"] * ts_us
            el_uj = rl["core_dynamic_w"] * tl_us
            p_steady = (el_uj - es_uj) / (tl_us - ts_us)
            e_full_uj = es_uj + p_steady * (t_full_us - ts_us)
            w_mean = e_full_uj / t_full_us
            method, slbl = "exact_differential", f"diff_{rs['sim_tiles']}_{rl['sim_tiles']}"
            mp = min(rs["match_pct"], rl["match_pct"])
            for hk in hier_totals[design]:
                hes = rs["hier_w"][hk] * ts_us
                hel = rl["hier_w"][hk] * tl_us
                hp = (hel - hes) / (tl_us - ts_us)
                hier_totals[design][hk] += (hes + hp * (t_full_us - ts_us)) / 1000.0
        group_rows.append(dict(
            gbps=RATE_GBPS, design=design, operator=op, k=k, tiles=tiles,
            method=method, slice_spec=slbl, cycles=fcyc,
            duration_us=round(t_full_us, 3), mean_core_dynamic_w=round(w_mean, 4),
            core_dynamic_energy_uj=round(e_full_uj, 3), match_pct=round(mp, 1),
        ))

    save_csv(OUT_ROOT / "saif_groups.csv", group_rows)

    summary_rows = []
    print("\n=== Optimized V3 Block 9 Summary @ 16 GB/s (200 MHz) ===", flush=True)
    for design in ("D1", "D2", "D3"):
        sub = [r for r in group_rows if r["design"] == design]
        tot_cyc = sum(r["cycles"] for r in sub)
        lat_ms = tot_cyc * CLK_NS * 1e-6
        gops = 2.0 * B9_MACS / (tot_cyc * CLK_NS)
        energy_mj = sum(r["core_dynamic_energy_uj"] for r in sub) / 1000.0
        mean_w = energy_mj / lat_ms
        gops_w = gops / mean_w
        lut, ff, dsp = area_map[design]
        eq_lut = lut + DSP_LUT_WEIGHT * dsp
        edap = (energy_mj * lat_ms * 1e-6 * eq_lut) / ((B9_MACS / 1e9) ** 2)
        min_match = min(r["match_pct"] for r in sub)
        summary_rows.append(dict(
            gbps=RATE_GBPS, design=design, block_cycles=tot_cyc,
            block_latency_ms=round(lat_ms, 4), gops=round(gops, 2),
            mean_core_dynamic_w=round(mean_w, 3), core_dynamic_energy_mj=round(energy_mj, 3),
            core_gops_per_w=round(gops_w, 2), core_lut=lut, core_ff=ff, core_dsp=dsp,
            core_eq_lut=eq_lut, core_edap_per_gmac2=round(edap, 3),
            min_saif_match_pct=round(min_match, 1),
        ))
        print(f"  16 GB/s | {design}: {gops:6.2f} GOPS | {lat_ms:6.4f} ms | "
              f"{mean_w:.3f} W | {energy_mj:6.3f} mJ | {gops_w:6.2f} GOPS/W | "
              f"EDAP={edap:6.3f} | min_match={min_match:.1f}%", flush=True)

    print("\n=== Optimized V3 D3 Module-Level Dynamic Energy Breakdown @ 16 GB/s ===", flush=True)
    d3_tot = summary_rows[2]["core_dynamic_energy_mj"]
    for hk, val in hier_totals["D3"].items():
        print(f"  {hk:10s}: {val:7.4f} mJ ({100.0*val/d3_tot:5.2f}%)", flush=True)

    save_csv(OUT_ROOT / "saif_block_summary.csv", summary_rows)
    (OUT_ROOT / "d3_hier_energy.json").write_text(json.dumps(hier_totals["D3"], indent=2))
    print("\nV3_OPT_BW16_DONE", flush=True)


if __name__ == "__main__":
    main()
