#!/usr/bin/env python3
# File: run_pe.py                          Author: wolf111108
# EN: Compare PE results against the same scalar scoreboard on portable RTL or UNISIM.
# 中文：用同一份整数参考结果检查 PE 的行为实现或厂商 DSP48E1 模型。
"""Run from any directory; the optional source directory contains glbl.v and unisims/."""
import argparse
from pathlib import Path
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--unisim-src", type=Path, metavar="DIR",
                        help="Vivado data/verilog/src, or the XilinxUnisimLibrary verilog/src directory")
    args = parser.parse_args()
    sources = []
    flags = ["-DBG_PE_BEHAVIORAL"]
    if args.unisim_src:
        root = args.unisim_src.resolve()
        sources = [root / "glbl.v", root / "unisims" / "DSP48E1.v"]
        for path in sources:
            if not path.is_file():
                parser.error(f"missing vendor simulation source {path}")
        flags = ["-s", "glbl"]
    v2 = Path(__file__).resolve().parents[2]
    pe = [v2 / "rtl/v2_drain_enable_ff.sv", *sorted((v2 / "rtl").glob("v2_pe_*.sv"))]
    tb = v2 / "sim" / "quick" / "tb_v2_pe.sv"
    with tempfile.TemporaryDirectory() as tmp:
        for channels in (34, 35):
            exe = Path(tmp) / f"pe_c{channels}.vvp"
            subprocess.run(["iverilog", "-g2012", "-s", "tb_v2_pe",
                            f"-Ptb_v2_pe.C={channels}", *flags, "-o", exe,
                            *pe, tb, *sources], check=True)
            result = subprocess.run(["vvp", exe], check=True, text=True, stdout=subprocess.PIPE)
            print(result.stdout, end="")
            if "UNIT_PASS" not in result.stdout.splitlines():
                raise SystemExit(f"PE test exited without UNIT_PASS (C={channels})")
    mode = "DSP48E1 UNISIM" if args.unisim_src else "behavioral"
    print(f"PASS ({mode}, both tail geometries)")


if __name__ == "__main__":
    main()
