"""Check a single digit plane over K tiles and profile its service intervals.
用独立的有符号位组参考值验证单平面 RTL，记录周期，可检查外部四平面重建。
Author: wolf111108
"""
import argparse
import hashlib
import json
import math
import random
import struct
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def packed(values, width):
    mask = (1 << width) - 1
    return sum((value & mask) << (lane * width) for lane, value in enumerate(values))


def write_words(path, values, bits):
    with path.open("w") as stream:
        for value in values:
            stream.write(f"{value & ((1 << bits) - 1):0{(bits + 3) // 4}x}\n")


def signed_digit(a, plane):
    # For -x, decompose x-1 in radix 4, then add the missing unit to digit 0.
    if a < 0:
        return -(((-a - 1) // (4 ** plane)) % 4 + int(plane == 0))
    return (a // (4 ** plane)) % 4


def compensated_mask(activations):
    return sum(1 << plane for plane in range(4)
               if any(signed_digit(a, plane) for a in activations))


def make_row(rng, pattern, index, p, keep):
    if pattern == "zero":
        return [0] * p
    if pattern == "half":
        # Construct and then check an exact shared mask (including negative LSBs).
        row = []
        for lane in range(p):
            magnitude = 0
            for plane in range(4):
                if (keep >> plane) & 1:
                    limit = 1 if plane == 3 else 3
                    digit = rng.randint(int(lane == 0), limit)
                    magnitude |= digit << (2 * plane)
            negative = (keep & 1) and rng.getrandbits(1)
            row.append(~magnitude if negative else magnitude)
        assert compensated_mask(row) == keep
        return row
    if index % 7 == 0:
        return [0] * p
    if index % 7 == 1:
        return [(-128, 127, -4, 3)[i % 4] for i in range(p)]
    if index % 7 == 2:
        return [rng.choice((-4, -1, 0, 2, 3)) for _ in range(p)]
    return [rng.randint(-128, 127) for _ in range(p)]


def generate(args, out):
    p, c, k_max = args.p, args.c, args.k
    lengths = [k_max] * args.tiles
    lengths[-1] = args.last_k if args.last_k is not None else k_max
    rng = random.Random(args.seed)
    act, weight = [], []
    planes = list(range(4)) if args.check_all_planes else [args.plane]
    counts = {plane: [] for plane in planes}
    sums = {plane: [0] * (p*c) for plane in planes}
    full_dot = [0] * (p*c)
    exponents = [(-64, -3, 0, 5, 63, -1, 2)[j % 7] for j in range(c)]
    for t, k in enumerate(lengths):
        # Each plane has floor(K/2) shared nonzero rows in the half workload.
        # Generating all four masks keeps A/W identical for every plane selection.
        keep = []
        if args.pattern == "half":
            for _ in range(4):
                bits = [1] * (k//2) + [0] * (k-k//2)
                rng.shuffle(bits)
                keep.append(bits)
        for plane in planes:
            counts[plane].append(0)
        for i in range(k):
            mask = sum(bits[i] << g for g, bits in enumerate(keep))
            a = make_row(rng, args.pattern, t * k_max + i, p, mask)
            w = [rng.randrange(-8, 8) for _ in range(c)]
            if i == 1:
                w[0] = -8
                w[-1] = 7
            act.append(packed(a, 8))
            weight.append(packed(w, 4))
            for plane in planes:
                digits = [signed_digit(value, plane) for value in a]
                counts[plane][-1] += int(any(digits))
                for lane, digit in enumerate(digits):
                    base = lane * c
                    for col, value in enumerate(w):
                        sums[plane][base+col] += digit * value
            if args.check_all_planes:
                for lane, activation in enumerate(a):
                    base = lane * c
                    for col, value in enumerate(w):
                        full_dot[base+col] += activation * value
        act.extend([0] * (k_max - k))
        weight.extend([0] * (k_max - k))
    write_words(out / "act.mem", act, 8*p)
    write_words(out / "weight.mem", weight, 4*c)
    return lengths, counts, sums, exponents, full_dot


def write_expected(out, sums, exponents):
    write_words(out / "exp.mem", exponents, 7)
    values = [((n + (1 << 31)) % (1 << 32)) - (1 << 31) for n in sums]
    fp32 = [int.from_bytes(struct.pack(">f", math.ldexp(n, exponents[i % len(exponents)])), "big")
            for i, n in enumerate(values)]
    write_words(out / "acc.mem", values, 32)
    write_words(out / "fp32.mem", fp32, 32)


def dequant_vectors(out):
    # Binary64 represents each exact integer times 2^e. The IEEE-f pack is the oracle.
    raw = {0, (1 << 31)-1, -(1 << 31)}
    for bit in range(31):
        base = 1 << bit
        ulp = max(1, base >> 23)
        for x in (base-1, base, base+1, base+ulp//2, base+ulp//2+1, base+ulp+ulp//2):
            if x < 1 << 31:
                raw.update((x, -x))
    words = []
    for x in sorted(raw):
        for e in (-64, -3, 0, 7, 63):
            fp = int.from_bytes(struct.pack(">f", math.ldexp(x, e)), "big")
            words.append(((e & 127) << 64) | ((x & 0xffffffff) << 32) | fp)
    write_words(out / "dequant.mem", words, 71)
    return len(words)


def run(command, cwd, logfile):
    with logfile.open("w") as stream:
        result = subprocess.run([str(v) for v in command], cwd=cwd, stdout=stream,
                                stderr=subprocess.STDOUT)
    if result.returncode:
        print(logfile.read_text()[-5000:], file=sys.stderr)
        raise RuntimeError(f"command failed (see {logfile})")


def compile_bench(args, out, top, params):
    # VCS takes +define+, while Icarus and Verilator accept -D.
    define_flag = "+define+" if args.sim == "vcs" else "-D"
    defines = [f"{define_flag}{k}={v}" for k, v in params.items()]
    vendor_files = []
    if args.unisim_src:
        vendor_files = [args.unisim_src / "glbl.v",
                        args.unisim_src / "unisims/DSP48E1.v"]
    else:
        defines.append(define_flag + "BG_PE_BEHAVIORAL")
    rtl = ["-f", "v2/rtl/files.f", HERE / (top + ".sv")]
    if args.sim == "iverilog":
        vendor = []
        if vendor_files:
            # End vendor GSR at 5 ns, inside the test's own 15 ns synchronous reset.
            vendor = ["-s", "glbl", "-Pglbl.ROC_WIDTH=5000", *vendor_files]
        exe = out / (top + ".vvp")
        run(["iverilog", "-g2012", "-s", top, *defines, "-o", exe, *rtl, *vendor],
            ROOT, out / (top + "_compile.log"))
        return ["vvp", exe]
    if args.sim == "vcs":
        exe = out / (top + "_simv")
        command = ["vcs", "-full64", "-sverilog", "-timescale=1ns/1ps", "-notice",
                   f"-Mdir={out / (top + '_csrc')}", "-o", exe, "-top", top,
                   *defines, *rtl]
        if vendor_files:
            # glbl becomes a second top level so the vendor GSR pulse exists.
            command += ["-Pglbl.ROC_WIDTH=5000", "-top", "glbl", *vendor_files]
        run(command, ROOT, out / (top + "_compile.log"))
        return [exe]
    obj = out / ("obj_" + top)
    run(["verilator", "--binary", "--timing", "--top-module", top, "--Mdir", obj,
         "-Wno-fatal", "-j", "2", *defines, *rtl], ROOT, out / (top + "_compile.log"))
    return [obj / ("V" + top)]


def summarize(path, args, mode, lengths, golden_counts):
    lines = [line.split() for line in path.read_text().splitlines()]
    tiles = []
    for fields in (line for line in lines if line[:1] == ["TILE"]):
        idx, load_start, load_end, compute_start, compute_done, issued = map(int, fields[1:])
        assert idx == len(tiles)
        k = lengths[idx]
        expected = k if mode == "dense" else golden_counts[idx]
        if issued != expected:
            raise ValueError(f"{mode} tile {idx}: expected {expected} issued groups, observed {issued}")
        if load_end - load_start + 1 != k or compute_done <= compute_start:
            raise ValueError(f"{mode} tile {idx}: inconsistent load or execute timestamps")
        overlap = sum(max(0, min(load_end+1, t["compute_done"]) -
                          max(load_start, t["compute_start"])) for t in tiles)
        tiles.append(dict(k=k, input_bytes=k * (args.p + (args.c+1)//2), load_start=load_start,
                          load_end=load_end, load_cycles=k, compute_start=compute_start,
                          compute_done=compute_done, compute_cycles=compute_done-compute_start,
                          load_overlap_cycles=overlap, issued_groups=issued))
    finished = [line for line in lines if line[:1] == ["DRAIN"]]
    if len(tiles) != len(lengths) or len(finished) != 1 or ["GEMM_PASS"] not in lines:
        raise ValueError(f"missing RTL completion records in {path}")
    ds, dd, last_out, beats, stalls = map(int, finished[0][1:])
    if beats != args.p*args.c or (mode == "skip_stalled" and stalls == 0):
        raise ValueError(f"incomplete output/stall exercise in {path}")
    if len(tiles) > 1 and not all(t["load_overlap_cycles"] > 0 for t in tiles[1:]):
        raise ValueError(f"missing ping-pong overlap in {path}")
    return dict(tiles=tiles, drain_start=ds, drain_done=dd, drain_cycles=dd-ds,
                last_out=last_out, output_beats=beats, output_stall_cycles=stalls,
                end_to_end_cycles=dd-tiles[0]["load_start"]+1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "build/v2-quick")
    parser.add_argument("--sim", choices=("iverilog", "verilator", "vcs"),
                        default="iverilog")
    parser.add_argument("--unisim-src", type=Path, metavar="DIR",
                        help="Icarus or VCS with Vivado data/verilog/src "
                             "(glbl.v and unisims/DSP48E1.v)")
    parser.add_argument("--p", type=int, default=2)
    parser.add_argument("--c", type=int, default=6)
    parser.add_argument("--k", type=int, default=17, help="K_MAX and regular tile length")
    parser.add_argument("--tiles", type=int, default=3, help="K tiles per output block")
    parser.add_argument("--last-k", type=int, help="short final tile, default equals --k")
    parser.add_argument("--plane", type=int, choices=range(4), default=0,
                        help="activation digit plane selected by each compute command")
    parser.add_argument("--check-all-planes", action="store_true",
                        help="also reconstruct a direct A8×W4 dot product from all four RTL ACC outputs")
    parser.add_argument("--seed", type=int, default=20261123)
    parser.add_argument("--pattern", choices=("mixed", "half", "zero"), default="mixed")
    args = parser.parse_args()
    if min(args.p, args.c, args.k, args.tiles) < 1 or args.p % 2:
        parser.error("require even P >= 2 and positive C, K, tiles")
    if args.last_k is not None and not 1 <= args.last_k <= args.k:
        parser.error("--last-k must be in [1, K]")
    if args.unisim_src:
        args.unisim_src = args.unisim_src.resolve()
        if args.sim == "verilator":
            parser.error("--unisim-src requires --sim iverilog or --sim vcs")
        for source in ("glbl.v", "unisims/DSP48E1.v"):
            if not (args.unisim_src / source).is_file():
                parser.error(f"missing {source} in {args.unisim_src}")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    # Remove a previous success marker even if compilation of the rerun fails.
    result_file = out / "metrics.json"
    if result_file.exists():
        result_file.unlink()
    lengths, counts, sums, exponents, full_dot = generate(args, out)
    write_expected(out, sums[args.plane], exponents)
    for unit, params in (("tb_v2_pe", {}), ("tb_v2_dequant", {"TB_FP_N": dequant_vectors(out)})):
        executable = compile_bench(args, out, unit, params)
        run(executable, out, out / (unit + ".log"))
        if "UNIT_PASS" not in (out / (unit + ".log")).read_text().splitlines():
            raise RuntimeError(f"missing {unit} success record")
    executable = compile_bench(args, out, "tb_v2_gemm",
                               dict(TB_P=args.p, TB_C=args.c, TB_K=args.k, TB_TILES=args.tiles))
    def run_mode(plane, mode, capture=False):
        tag = "contribution" if capture else mode
        path = out / f"plane{plane}_{tag}.log"
        command = [*executable, f"+last_k={lengths[-1]}", f"+plane={plane}",
                   f"+skip={int(mode != 'dense')}", f"+stall={int(mode == 'skip_stalled')}"]
        if capture:
            command.append("+capture_outputs")
        run(command, out, path)
        return summarize(path, args, mode, lengths, counts[plane])

    modes = {}
    for mode in ("skip", "dense", "skip_stalled"):
        modes[mode] = run_mode(args.plane, mode)
    if args.check_all_planes:
        reconstruction = [0] * len(full_dot)
        scaled_sums = [0] * len(full_dot)
        exact_contributions = [True] * len(full_dot)
        # Leave room for the largest digit weight (2^6) in signed cfg_exp.
        base_exp = [min(exponent, 57) for exponent in exponents]
        for plane in range(4):
            write_expected(out, sums[plane], [e + 2*plane for e in base_exp])
            run_mode(plane, "skip", capture=True)
            captured = (out / f"rtl_outputs_plane{plane}.mem").read_text().splitlines()
            if len(captured) != len(full_dot):
                raise ValueError(f"plane {plane}: incomplete RTL output capture")
            for i, words in enumerate(captured):
                acc_hex, fp_hex = words.split()
                acc = int.from_bytes(bytes.fromhex(acc_hex), "big", signed=True)
                fp = struct.unpack(">f", bytes.fromhex(fp_hex))[0]
                reconstruction[i] += acc << (2*plane)
                # Exact binary scaling expresses each FP32 output in base-scale units.
                units = int(math.ldexp(fp, -base_exp[i % args.c]))
                scaled_sums[i] += units
                # Every such signed integer fits both the ACC and FP32 significand.
                exact_contributions[i] &= abs(sums[plane][i]) <= (1 << 24)
        for i, (actual, expected) in enumerate(zip(reconstruction, full_dot)):
            if (actual - expected) % (1 << 32):
                raise ValueError(f"four-plane reconstruction failed at flat output index {i}")
            if exact_contributions[i] and scaled_sums[i] != expected:
                raise ValueError(f"dequantized plane sum failed at flat output index {i}")
        write_expected(out, sums[args.plane], exponents)
    vector_sha = {name: hashlib.sha256((out / name).read_bytes()).hexdigest()
                  for name in ("act.mem", "weight.mem", "exp.mem", "acc.mem", "fp32.mem")}
    result = dict(p=args.p, c=args.c, k_max=args.k, tile_k=lengths, output_bytes=4*args.p*args.c,
                  pattern=args.pattern, seed=args.seed, simulator=args.sim,
                  dsp_model="DSP48E1 UNISIM" if args.unisim_src else "behavioral",
                  digit_plane=args.plane, detection_window_k=16,
                  expected_kept_groups=counts[args.plane], sha256=vector_sha, mode=modes)
    if args.check_all_planes:
        result["reconstructed_acc32_checked"] = len(full_dot)
        result["weighted_fp32_planes_checked"] = 4 * len(full_dot)
        result["exact_fp32_contribution_sums_checked"] = sum(exact_contributions)
    result_file.write_text(json.dumps(result, indent=2) + "\n")
    for name, mode in modes.items():
        print(f"{name:12} compute={[t['compute_cycles'] for t in mode['tiles']]} "
              f"drain={mode['drain_cycles']} outputs={mode['output_beats']}")
    print(f"PASS {result_file}")


if __name__ == "__main__":
    main()
