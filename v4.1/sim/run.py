#!/usr/bin/env python3
"""Replay the V3.1 DDR tests on V4 and check pre-requantization ACC12 results."""
import csv
import hashlib
from pathlib import Path
import re
import runpy
import subprocess
import sys

import numpy as np

V = Path(__file__).resolve().parents[1]
ROOT = V.parent
REF = ROOT / "v3.1"
sys.dont_write_bytecode = True


def make_planes(work, cases):
    """Decode the actual little-endian DDR image. Compute in int32, before masking."""
    data = b"".join(bytes.fromhex(line)[::-1] for line in (work/"input.mem").read_text().splitlines())
    offset = 0
    ranges = []
    with (work/"planes.mem").open("w") as out:
        for case, (k, chunks, groups, reuse, qk, _) in enumerate(cases):
            ncol = 4 if qk else 1
            size = groups*ncol*chunks*k*128
            packed = np.frombuffer(data, np.uint8, size, offset)
            offset += size
            w = np.stack((packed & 15, packed >> 4), axis=1).astype(np.int32)
            w = ((w ^ 8) - 8).reshape(groups, ncol, chunks, k, 256)
            padded = (k+15)//16*16
            count = chunks*padded*10
            low, high = 2047, -2048
            for group in range(groups):
                for _ in range(reuse):
                    a = np.frombuffer(data, np.int8, count, offset).astype(np.int32)
                    offset += (count+63)//64*64
                    a = a.reshape(chunks, padded, 10)[:, :k]
                    for col in range(ncol):
                        for chunk, x in enumerate(a):
                            neg = x < 0
                            magnitude = np.where(neg, ~x, x)
                            for plane in range(4):
                                digit = (magnitude >> (2*plane)) & 3
                                if plane == 0:
                                    digit += neg
                                sums = np.where(neg, -digit, digit).T @ w[group, col, chunk]
                                low, high = min(low, int(sums.min())), max(high, int(sums.max()))
                                if low < -2048 or high > 2047:
                                    raise ValueError(f"case {case} exceeds ACC12: {low}..{high}")
                                # L64 drains four interleaved column groups, bottom row first.
                                for lane_group in range(4):
                                    for row in sums[::-1, lane_group::4]:
                                        print("".join(f"{v:03x}" for v in row[::-1] & 4095), file=out)
            ranges.append((low, high))
    if offset != len(data):
        raise ValueError("DDR image size does not match jobs")
    return ranges


def results(log, version):
    text = log.read_text()
    if f"V{version}_PASS overflow RRESP BRESP" not in text:
        raise RuntimeError(f"incomplete regression: {log}")
    pattern = r"PASS case=(\d+) K=(\d+) qk=(\d+) cycles=(\d+) R=(\d+) W=(\d+) outstanding=(\d+)/(\d+)"
    return [tuple(map(int, match)) for match in re.findall(pattern, text)]


def run(work):
    work.mkdir(parents=True, exist_ok=True)
    ref = runpy.run_path(str(REF/"sim/run.py"))
    ref["generate"](work)
    evidence = REF/"evidence"
    if (work/"jobs.txt").read_bytes() != (evidence/"jobs.txt").read_bytes():
        raise ValueError("V3.1 reference jobs changed")
    for line in (evidence/"vectors.sha256").read_text().splitlines():
        digest, name = line.split()
        if hashlib.sha256((work/name).read_bytes()).hexdigest() != digest:
            raise ValueError(f"V3.1 reference changed: {name}")
    ranges = make_planes(work, ref["CASES"])
    subprocess.run(["bash", V/"impl/prepare_rtl.sh", work], check=True)
    files = (work/"prepared_rtl/files.f").read_text().splitlines()
    files += [REF/"sim/axi_ddr_model.sv", V/"sim/tb_system.sv"]
    subprocess.run(["vcs", "-full64", "-sverilog", "-timescale=1ns/1ps", "-top", "tb_system",
                    "+define+BG_PE_BEHAVIORAL", "+define+V2_ACC_SNAPSHOT",
                    "+define+V2_ROW_ZERO_GATE", "-l", "compile.log", *files], cwd=work, check=True)
    subprocess.run(["./simv", "-l", "run.log"], cwd=work, check=True)
    old, new = results(evidence/"timing01/run.log", 31), results(work/"run.log", 41)
    if len(old) != len(new) or len(new) != len(ranges):
        raise RuntimeError("incomplete comparison")
    with (work/"comparison.csv").open("w", newline="") as dest:
        writer = csv.writer(dest, lineterminator="\n")
        writer.writerow("case k qk v31_cycles v41_cycles delta read_beats write_beats v31_max_r v31_max_w v41_max_r v41_max_w plane_min plane_max".split())
        for i, (a, b) in enumerate(zip(old, new)):
            if a[:3] != b[:3] or b[0] != i or a[4:6] != b[4:6]:
                raise RuntimeError(f"case or transfer counts changed: {a} vs {b}")
            writer.writerow([*a[:3], a[3], b[3], b[3]-a[3], *b[4:6], *a[6:], *b[6:], *ranges[i]])
    print((work/"comparison.csv").read_text())


if __name__ == "__main__":
    run(Path(sys.argv[1]).resolve())
