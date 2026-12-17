#!/usr/bin/env python3
"""Measure post-route 200-MHz gate-level SAIF core power & energy for V3 (D1/D2/D3)
on captured pi0.5 Block 9 (KV-INT4, Softmax enabled on QK) at 4, 8, and 16 GB/s.
Uses full-trace SAIF for sub-ops <= 50,000 cycles and steady-state representative slicing
(matching v2's full_saif=False methodology) for larger sub-ops, scaled by exact full-trace
V3 RTL cycles from panel_b_groups.csv.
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
FULL_CYCLE_LIMIT = 50_000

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


def choose_slice_tiles(tiles: int, reuse: int, full_cycles: int, softmax: int) -> int:
    if full_cycles <= FULL_CYCLE_LIMIT:
        return tiles
    if reuse == 1:
        st = min(tiles, 12)
    else:
        st = min(tiles, max(2 * reuse, 8)) if (2 * reuse <= 40) else min(tiles, reuse)
    if softmax and st >= 4:
        st = (st // 4) * 4
    return max(st, reuse)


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
        raise RuntimeError(f"Gate VCS compile failed for {mode}:\n{r.stdout[-2000:]}\n{r.stderr[-2000:]}")
    (work / "compiled.ok").touch()
    return exe


def run_one_power(task: dict, gate_exes: dict[str, Path], dcps: dict[str, Path],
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
    st = task["slice_tiles"]
    sim_issues = task["issues"] if st == task["tiles"] else prefix_issues(
        vdir / "act.mem", task["k"], st, task["skip"], p=10
    )

    scratch = Path(tempfile.mkdtemp(prefix=f"v3saif_{task['id']}_", dir=shm_root))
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
    full_cycles = task["full_cycles"]
    t_us = full_cycles * CLK_NS / 1000.0
    res = dict(
        id=task["id"],
        gbps=task["gbps"],
        design=task["design"],
        operator=task["operator"],
        k=task["k"],
        tiles=task["tiles"],
        slice_tiles=st,
        softmax=task["softmax"],
        cycles=full_cycles,
        sim_cycles=sim_cycles,
        duration_us=t_us,
        saif_bytes=saif_bytes,
        core_dynamic_w=float(summ["core_dynamic_w"]),
        device_dynamic_w=float(summ["device_dynamic_w"]),
        device_static_w=float(summ["device_static_w"]),
        total_on_chip_w=float(summ["total_on_chip_w"]),
        match_pct=float(summ["match_pct"]),
        core_dynamic_energy_uj=float(summ["core_dynamic_w"]) * t_us,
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
    for p in shm_root.glob("v3saif_*"):
        shutil.rmtree(p, ignore_errors=True)

    vivado_root = Path(os.environ["XILINX_VIVADO"])
    vivado_bin = vivado_root / "bin/vivado"
    serial_dir = OUT_ROOT / "route_serial"
    snap_dir = OUT_ROOT / "route_snapshot_rzg"
    dcps = {
        "serial": serial_dir / "v3_gemm_core_routed.dcp",
        "snapshot_rzg": snap_dir / "v3_gemm_core_routed.dcp",
    }
    funcsims = {
        "serial": serial_dir / "v3_gemm_core_funcsim.v",
        "snapshot_rzg": snap_dir / "v3_gemm_core_funcsim.v",
    }
    area_map = {
        "D1": parse_routed_area(serial_dir / "routed_hierarchy.rpt"),
        "D2": parse_routed_area(serial_dir / "routed_hierarchy.rpt"),
        "D3": parse_routed_area(snap_dir / "routed_hierarchy.rpt"),
    }
    print(f"[Area] Routed V3 core area: {area_map}", flush=True)

    gate_root = OUT_ROOT / "compile_gate"
    gate_exes = {
        "serial": compile_gate("serial", funcsims["serial"], vivado_root, gate_root),
        "snapshot_rzg": compile_gate("snapshot_rzg", funcsims["snapshot_rzg"], vivado_root, gate_root),
    }

    full_cyc_map = {}
    for r in csv.DictReader(PANEL_B_GROUPS.open()):
        full_cyc_map[(int(r["gbps"]), r["design"], r["operator"], int(r["k"]))] = int(r["cycles"])

    v2_groups_all = list(csv.DictReader(V2_GROUPS_CSV.open()))
    prof_map = [
        ("D1", "dense_l64", "serial", 0),
        ("D2", "skip_l64", "serial", 1),
        ("D3", "skip_l64_snapshot_reuse", "snapshot_rzg", 1),
    ]
    rates = (4, 8, 16)
    tasks = []
    for bw in rates:
        for design, v2_prof, mode, skip in prof_map:
            for g in (r for r in v2_groups_all if r["profile"] == v2_prof):
                op = g["operator"]
                k = int(g["k"])
                tiles = int(g["tiles"])
                reuse = int(g["reuse_tiles"])
                sm = 1 if op == "qk" else 0
                fcyc = full_cyc_map[(bw, design, op, k)]
                st = choose_slice_tiles(tiles, reuse, fcyc, sm)
                tid = f"bw{bw}_{design}_{op}_k{k}"
                tasks.append(dict(
                    id=tid, gbps=bw, design=design, mode=mode,
                    operator=op, k=k, tiles=tiles, slice_tiles=st,
                    reuse=reuse, issues=int(g["issues"]), full_cycles=fcyc,
                    skip=skip, softmax=sm,
                    vec_dir=B9_VEC_ROOT / op / f"k{k}",
                    dest=OUT_ROOT / "saif_power" / f"bw{bw}" / design / f"{op}_k{k}",
                ))

    vivado_sem = threading.Semaphore(8)
    print(f"[Run] Executing {len(tasks)} V3 gate-level SAIF + Vivado report_power jobs (16 VCS / 8 Vivado)...", flush=True)
    results = []
    with ThreadPoolExecutor(max_workers=16) as ex:
        futs = {ex.submit(run_one_power, t, gate_exes, dcps, vivado_bin, shm_root, vivado_sem): t for t in tasks}
        done = 0
        for fut in as_completed(futs):
            res = fut.result()
            results.append(res)
            done += 1
            if done % 5 == 0 or done == len(tasks):
                print(f"  SAIF power progress: {done}/{len(tasks)} (last={res['id']} {res['core_dynamic_w']:.3f}W match={res['match_pct']:.1f}%)", flush=True)

    results.sort(key=lambda r: (r["gbps"], r["design"], r["operator"], r["k"]))
    save_csv(OUT_ROOT / "v3_saif_groups_power.csv", results)

    summary_rows = []
    for bw in rates:
        for design in ("D1", "D2", "D3"):
            sub = [r for r in results if r["gbps"] == bw and r["design"] == design]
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
    print("\nV3_SAIF_POWER_DONE", flush=True)


if __name__ == "__main__":
    main()
