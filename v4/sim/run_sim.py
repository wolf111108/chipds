#!/usr/bin/env python3
"""Run V4 with deterministic V3 golden vectors and VCS."""
import argparse
from pathlib import Path
import runpy
import subprocess

ROOT = Path(__file__).resolve().parents[2]
V4 = ROOT / "v4"


def run(mode: str, work: Path, plane_width: int) -> None:
    work.mkdir(parents=True, exist_ok=True)
    runpy.run_path(str(ROOT / "v3/sim/run_sim.py"))["gen_vectors"](work)
    rtl = [str(ROOT / name) for name in (V4 / "rtl/files.f").read_text().splitlines() if name]
    flags = ["+define+BG_PE_BEHAVIORAL"]
    if plane_width == 16:
        flags.append("+define+V4_TEST_ACC16")
    if mode == "snapshot_rzg":
        flags += ["+define+V2_ACC_SNAPSHOT", "+define+V2_ROW_ZERO_GATE"]
    print(f"V4 {mode} in {work}", flush=True)
    subprocess.run(["vcs", "-full64", "-sverilog", "-timescale=1ns/1ps",
                    "-top", "tb_v4_gemm_core", *flags, *rtl,
                    str(V4 / "sim/tb_v4_gemm_core.sv"), "-l", "compile.log"],
                   cwd=work, check=True)
    subprocess.run(["./simv", "-l", "sim.log"], cwd=work, check=True)
    if "V4_SIM_PASS" not in (work / "sim.log").read_text():
        raise SystemExit(f"{mode} did not reach the end of the scoreboard")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["serial", "snapshot_rzg", "both"], default="both")
    parser.add_argument("--plane-width", type=int, choices=[12, 16], default=12)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    out = args.out or ROOT / f"build/v4_sim_acc{args.plane_width}"
    for mode in (["serial", "snapshot_rzg"] if args.mode == "both" else [args.mode]):
        run(mode, out.resolve() / mode, args.plane_width)
