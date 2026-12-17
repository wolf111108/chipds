#!/usr/bin/env python3
"""Run the 54 missing companion gate-level SAIF slices (s4 for D1/D2 l12, l20 for D3 s10,
l80 for D3 qk s40) and compute exact two-point differential steady-state power & energy
matching v2's exact_differential methodology.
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
OUT_ROOT = REPO / "outputs/v3_fig7"
B9_VEC_ROOT = REPO / "outputs/2026-12-09_pi05_bw4-bw8-saif-power-10x256/kv_int4_vectors"
PANEL_B_GROUPS = OUT_ROOT / "panel_b_groups.csv"
V2_GROUPS_CSV = REPO / "experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/kv_int4/vcs_rtl/groups.csv"

CLK_NS = 5.0
B9_MACS = 1_073_561_600
DSP_LUT_WEIGHT = 72

PASS_RE = re.compile(
    r"V3_BW_PASS\s+cycles=(\d+)\s+issues=(\d+)\s+bypass_beats=(\d+)\s+"
    r"sm_beats=(\d+)\s+sm_runs=(\d+)\s+sm_cycles=(\d+)"
)


def parse_routed_area(hier_rpt: Path) -> tuple[int, int]:
    for line in hier_rpt.read_text().splitlines():
        if "| v3_gemm_core " in line and "(top)" in line:
            cols = [c.strip() for c in line.split("|") if c.strip()]
            return int(cols[2]), int(cols[9])
    raise ValueError(f"Could not parse v3_gemm_core area from {hier_rpt}")


def run_companion(task: dict, gate_exes: dict[str, Path], dcps: dict[str, Path],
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
    st = task["comp_tiles"]
    sim_issues = prefix_issues(vdir / "act.mem", task["k"], st, task["skip"], p=10)

    scratch = Path(tempfile.mkdtemp(prefix=f"v3diff_{task['id']}_", dir=shm_root))
    saif_path = scratch / "core.saif"
    sub_env = dict(os.environ, TMPDIR=str(scratch))
    try:
        wname = "resident_w.mem" if task["reuse"] > 1 else "weight.mem"
        qk4 = 1 if (task["operator"] == "qk" and task["reuse"] > 1) else 0
        cmd = [
            str(exe), "+vcs+lic+wait",
            f"+tiles={st}",
            f"+skip={task['skip']}",
            f"+issues={sim_issues}",
            f"+k={task['k']}",
            f"+gbps={task['gbps']}",
            f"+reuse_tiles={task['reuse']}",
            f"+softmax={task['softmax']}",
            f"+qk_resident_4col={qk4}",
            f"+act_file={vdir / 'act.mem'}",
            f"+weight_file={vdir / wname}",
            "+no_metrics_file=1",
            f"+saif_out={saif_path}",
        ]
        r = subprocess.run(cmd, cwd=scratch, capture_output=True, text=True, env=sub_env)
        (dest / "gate_sim.log").write_text(r.stdout + "\n" + r.stderr)
        m = PASS_RE.search(r.stdout)
        if r.returncode != 0 or not m or not saif_path.is_file() or saif_path.stat().st_size == 0:
            raise RuntimeError(f"Gate sim failed for {task['id']}:\n{r.stdout[-1000:]}\n{r.stderr[-1000:]}")
        sim_cycles = int(m.group(1))
        saif_bytes = saif_path.stat().st_size

        with vivado_sem:
            vr = subprocess.run(
                [str(vivado_bin), "-mode", "batch", "-nojournal",
                 "-log", str(dest / "vivado_power.log"),
                 "-source", str(V3_DIR / "impl/v3_power.tcl"),
                 "-tclargs", str(dcp), str(saif_path), str(dest)],
                cwd=scratch, capture_output=True, text=True, env=sub_env,
            )
            if vr.returncode != 0 or not (dest / "summary.json").is_file():
                raise RuntimeError(f"Vivado report_power failed for {task['id']}:\n{vr.stdout[-1500:]}\n{vr.stderr[-1500:]}")
    finally:
        shutil.rmtree(scratch, ignore_errors=True)

    summ = json.loads((dest / "summary.json").read_text())
    res = dict(
        id=task["id"],
        gbps=task["gbps"],
        design=task["design"],
        operator=task["operator"],
        k=task["k"],
        slice_tiles=st,
        sim_cycles=sim_cycles,
        saif_bytes=saif_bytes,
        core_dynamic_w=float(summ["core_dynamic_w"]),
        match_pct=float(summ["match_pct"]),
    )
    done_file.write_text(json.dumps(res, indent=2))
    return res


def save_csv(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if not rows:
        return
    fieldnames = []
    for r in rows:
        for k in r.keys():
            if k not in fieldnames:
                fieldnames.append(k)
    with path.open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fieldnames)
        w.writeheader()
        w.writerows(rows)


def main() -> None:
    shm_root = Path("/dev/shm") if Path("/dev/shm").is_dir() else Path("/tmp")
    for p in shm_root.glob("v3diff_*"):
        shutil.rmtree(p, ignore_errors=True)

    vivado_root = Path(os.environ["XILINX_VIVADO"])
    vivado_bin = vivado_root / "bin/vivado"
    serial_dir = OUT_ROOT / "route_serial"
    snap_dir = OUT_ROOT / "route_snapshot_rzg"
    dcps = {
        "serial": serial_dir / "v3_gemm_core_routed.dcp",
        "snapshot_rzg": snap_dir / "v3_gemm_core_routed.dcp",
    }
    gate_exes = {
        "serial": OUT_ROOT / "compile_gate/serial/simv_gate",
        "snapshot_rzg": OUT_ROOT / "compile_gate/snapshot_rzg/simv_gate",
    }
    area_map = {
        "D1": parse_routed_area(serial_dir / "routed_hierarchy.rpt"),
        "D2": parse_routed_area(serial_dir / "routed_hierarchy.rpt"),
        "D3": parse_routed_area(snap_dir / "routed_hierarchy.rpt"),
    }

    # Load all 99 existing done.json results
    v2_groups_all = list(csv.DictReader(V2_GROUPS_CSV.open()))
    full_cyc_map = {
        (int(r["gbps"]), r["design"], r["operator"], int(r["k"])): int(r["cycles"])
        for r in csv.DictReader(PANEL_B_GROUPS.open())
    }
    prof_map = [
        ("D1", "dense_l64", "serial", 0),
        ("D2", "skip_l64", "serial", 1),
        ("D3", "skip_l64_snapshot_reuse", "snapshot_rzg", 1),
    ]
    rates = (4, 8, 16)

    existing = {}
    comp_tasks = []
    for bw in rates:
        for design, v2_prof, mode, skip in prof_map:
            for g in (r for r in v2_groups_all if r["profile"] == v2_prof):
                op = g["operator"]
                k = int(g["k"])
                tiles = int(g["tiles"])
                reuse = int(g["reuse_tiles"])
                sm = 1 if op == "qk" else 0
                base_done = OUT_ROOT / "saif_power" / f"bw{bw}" / design / f"{op}_k{k}" / "done.json"
                d = json.loads(base_done.read_text())
                st = int(d.get("slice_tiles", tiles))
                existing[(bw, design, op, k)] = d
                if st < tiles:
                    # Choose companion slice:
                    # D1/D2 have st=12 -> companion is 4 (diff_4_12)
                    # D3 reuse=5 have st=10 -> companion is 20 (diff_10_20)
                    # D3 qk reuse=40 have st=40 -> companion is 80 (diff_40_80)
                    if reuse == 1 and st == 12:
                        ct = 4
                    elif reuse == 5 and st == 10:
                        ct = 20
                    elif reuse == 40 and st == 40:
                        ct = 80
                    else:
                        ct = min(tiles, st * 2)
                    comp_tasks.append(dict(
                        id=f"bw{bw}_{design}_{op}_k{k}_c{ct}",
                        gbps=bw, design=design, mode=mode,
                        operator=op, k=k, tiles=tiles, reuse=reuse,
                        skip=skip, softmax=sm, comp_tiles=ct,
                        vec_dir=B9_VEC_ROOT / op / f"k{k}",
                        dest=OUT_ROOT / "saif_power_comp" / f"bw{bw}" / design / f"{op}_k{k}_t{ct}",
                    ))

    print(f"[Patch] Executing {len(comp_tasks)} companion SAIF slices (16 VCS / 8 Vivado)...", flush=True)
    vivado_sem = threading.Semaphore(8)
    comp_res = {}
    with ThreadPoolExecutor(max_workers=16) as ex:
        futs = {ex.submit(run_companion, t, gate_exes, dcps, vivado_bin, shm_root, vivado_sem): t for t in comp_tasks}
        done = 0
        for fut in as_completed(futs):
            res = fut.result()
            comp_res[(res["gbps"], res["design"], res["operator"], res["k"])] = res
            done += 1
            if done % 6 == 0 or done == len(comp_tasks):
                print(f"  Companion progress: {done}/{len(comp_tasks)} (last={res['id']} {res['core_dynamic_w']:.3f}W match={res['match_pct']:.1f}%)", flush=True)

    # Combine into exact two-point differential group & block tables
    group_rows = []
    for bw in rates:
        for design, v2_prof, mode, skip in prof_map:
            for g in (r for r in v2_groups_all if r["profile"] == v2_prof):
                op = g["operator"]
                k = int(g["k"])
                tiles = int(g["tiles"])
                key = (bw, design, op, k)
                d = existing[key]
                full_cyc = full_cyc_map[key]
                t_full_us = full_cyc * CLK_NS / 1000.0
                if key in comp_res:
                    c = comp_res[key]
                    # Order as (short, long)
                    st1, cyc1, w1 = int(d["slice_tiles"]), int(d["sim_cycles"]), float(d["core_dynamic_w"])
                    st2, cyc2, w2 = int(c["slice_tiles"]), int(c["sim_cycles"]), float(c["core_dynamic_w"])
                    if st1 < st2:
                        ts_us, ws, tl_us, wl, s_lbl = cyc1 * CLK_NS / 1000.0, w1, cyc2 * CLK_NS / 1000.0, w2, f"diff_{st1}_{st2}"
                    else:
                        ts_us, ws, tl_us, wl, s_lbl = cyc2 * CLK_NS / 1000.0, w2, cyc1 * CLK_NS / 1000.0, w1, f"diff_{st2}_{st1}"
                    es_uj = ws * ts_us
                    el_uj = wl * tl_us
                    p_steady = (el_uj - es_uj) / (tl_us - ts_us)
                    e_full_uj = es_uj + p_steady * (t_full_us - ts_us)
                    w_mean = e_full_uj / t_full_us
                    method = "exact_differential"
                    match_pct = min(float(d["match_pct"]), float(c["match_pct"]))
                else:
                    w_mean = float(d["core_dynamic_w"])
                    p_steady = w_mean
                    e_full_uj = w_mean * t_full_us
                    method = "full"
                    s_lbl = f"full_{tiles}"
                    match_pct = float(d["match_pct"])
                group_rows.append(dict(
                    gbps=bw, design=design, operator=op, k=k, tiles=tiles,
                    method=method, slice_spec=s_lbl,
                    cycles=full_cyc, duration_us=round(t_full_us, 3),
                    mean_core_dynamic_w=round(w_mean, 4),
                    steady_w=round(p_steady, 4),
                    core_dynamic_energy_uj=round(e_full_uj, 3),
                    match_pct=round(match_pct, 1),
                ))

    save_csv(OUT_ROOT / "v3_saif_groups_power.csv", group_rows)

    summary_rows = []
    for bw in rates:
        for design in ("D1", "D2", "D3"):
            sub = [r for r in group_rows if r["gbps"] == bw and r["design"] == design]
            tot_cyc = sum(r["cycles"] for r in sub)
            lat_ms = tot_cyc * CLK_NS * 1e-6
            gops = 2.0 * B9_MACS / (tot_cyc * CLK_NS)
            energy_mj = sum(r["core_dynamic_energy_uj"] for r in sub) / 1000.0
            mean_w = energy_mj / lat_ms
            gops_w = gops / mean_w
            lut, dsp = area_map[design]
            eq_lut = lut + DSP_LUT_WEIGHT * dsp
            edap = (energy_mj * lat_ms * 1e-6 * eq_lut) / ((B9_MACS / 1e9) ** 2)
            min_match = min(r["match_pct"] for r in sub)
            summary_rows.append(dict(
                gbps=bw, design=design,
                block_cycles=tot_cyc, block_latency_ms=round(lat_ms, 4),
                gops=round(gops, 2), mean_core_dynamic_w=round(mean_w, 3),
                core_dynamic_energy_mj=round(energy_mj, 3),
                core_gops_per_w=round(gops_w, 2),
                core_lut=lut, core_dsp=dsp, core_eq_lut=eq_lut,
                core_edap_per_gmac2=round(edap, 3),
                min_saif_match_pct=round(min_match, 1),
            ))
            print(f"  {bw:2d} GB/s | {design}: {gops:6.2f} GOPS | {lat_ms:6.3f} ms | "
                  f"{mean_w:.3f} W | {energy_mj:6.3f} mJ | {gops_w:6.2f} GOPS/W | "
                  f"EDAP={edap:6.3f} | min_match={min_match:.1f}%", flush=True)

    save_csv(OUT_ROOT / "v3_saif_block_summary.csv", summary_rows)
    print("\nV3_SAIF_DIFF_PATCH_DONE", flush=True)


if __name__ == "__main__":
    main()
