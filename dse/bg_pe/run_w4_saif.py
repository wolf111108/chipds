#!/usr/bin/env python3
"""Replay a shared 50%-zero eight-token BG trace on the seven W4 products tops."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import random
import shutil
import subprocess
import tempfile

from activity import power_row
from generate import HERE, ROOT, emit_case

CASES = ["bg4_a8c256_" + s for s in
         ("soft", "r2c3", "p3_3_2", "p2_2_2_2", "p4_4", "p6_2", "p8")]
DEFAULT_RUN = HERE / "out/xc7vx690tffg1761-2_5.0ns_route/compare"


def rows_by_case(path, field, value):
    with path.open() as f:
        rows = [r for r in csv.DictReader(f) if r[field] == value and r["case"] in CASES]
    if sorted(r["case"] for r in rows) != sorted(CASES):
        raise ValueError(f"{path}: require exactly one {value} row per W4 candidate")
    return {r["case"]: r for r in rows}


def preflight(run):
    manifest = json.loads((run / "manifest.json").read_text())
    for path, digest in manifest["source_sha256"].items():
        if hashlib.sha256((ROOT / path).read_bytes()).hexdigest() != digest:
            raise ValueError(f"RTL/generator differs from routed run: {path}")
    specs = {s["name"]: s for s in manifest["cases"]}
    route = rows_by_case(run / "summary.csv", "stage", "route")
    base = rows_by_case(run / "power_summary.csv", "activity_model", "vectorless")
    for name in CASES:
        s, r, b = specs[name], route[name], base[name]
        if (s["wb"], s["r"], s["c"], s["gate"], s["boundary"]) != (4, 8, 256, 0, "products"):
            raise ValueError(f"Wrong array configuration for {name}")
        if (r["part"] != "xc7vx690tffg1761-2" or float(r["period_ns"]) != 5
                or int(r["products_per_cycle"]) != 2048 or float(b["dynamic_w"]) <= 0
                or any(r[k] != b[k] for k in ("part", "period_ns", "products_per_cycle", "dsp48e1"))
                or (run / name / "route.dcp").stat().st_size == 0):
            raise ValueError(f"Invalid route or vectorless baseline for {name}")
    return specs, route, base


def trace(directory, samples, seed):
    rng = random.Random(seed)
    all_codes = [[(int(q < 0), (((~q if q < 0 else q) >> (2*g)) & 3)
                  + int(g == 0 and q < 0)) for q in range(-128, 128)] for g in range(4)]
    zero_codes = [[lane for lane in level if lane[1] == 0] for level in all_codes]
    mask = [True, False] * (samples // 2)
    rng.shuffle(mask)
    zero_lanes = zero_weights = 0
    path = directory / "inputs.mem"
    with path.open("w") as f:
        for n in range(64 + samples):
            zero = mask[n-64] if n >= 64 else bool(rng.getrandbits(1))
            level = n % 4
            # Sample signed A8 codes conditioned on the desired pack class.
            while True:
                pool = zero_codes[level] if zero else all_codes[level]
                lanes = [rng.choice(pool) for _ in range(8)]
                digits = [d for sign, d in lanes]
                if zero or any(digits):
                    break
            signs = sum(sign << i for i, (sign, _) in enumerate(lanes))
            weights = rng.getrandbits(1024)  # 256 independent signed INT4 codes
            w_hex = f"{weights:0256x}"
            packed = sum(d << (3*i) for i, d in enumerate(digits))
            f.write(f"{w_hex}{signs:02x}{packed:06x}\n")
            if n >= 64:
                zero_lanes += digits.count(0)
                zero_weights += w_hex.count("0")
    meta = dict(model="synthetic_w4_p8_pack50", seed=seed, samples=samples,
                zero_packs=sum(mask), zero_activation_lanes=zero_lanes,
                zero_weight_lanes=zero_weights, warmup_cycles=64,
                weight_model="uniform signed INT4 refreshed each cycle",
                sha256=hashlib.sha256(path.read_bytes()).hexdigest())
    (directory / "trace.json").write_text(json.dumps(meta, indent=2) + "\n")
    return path, meta


def bench(name, memory, samples):
    literal = str(memory).replace("\\", "\\\\").replace('"', '\\"')
    return f'''`timescale 1ns/1ps
module tb_activity;
    reg clk=0, rst=1;
    always #2.5 clk=~clk;
    reg [23:0] d;
    reg [7:0] token_sign;
    reg [1023:0] w;
    reg [1055:0] stimulus [0:{samples+63}];
    wire out_valid;
    wire [14335:0] products;
    {name} dut(.clk(clk), .rst(rst), .ce(1'b1), .in_valid(1'b1),
        .d(d), .token_sign(token_sign), .w(w), .w_signed({{256{{1'b1}}}}),
        .out_valid(out_valid), .products(products));
    integer n;
    initial begin
        $readmemh("{literal}", stimulus);
        for (n=0; n<{samples+64}; n=n+1) begin
            if (n>0) @(negedge clk);
            rst=(n<32);
            {{w,token_sign,d}}=stimulus[n];
            if (^stimulus[n] === 1'bx) $fatal(1, "Missing stimulus at cycle %0d", n);
        end
        repeat (4) @(posedge clk);
        $finish;
    end
endmodule
'''


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("run_dir", type=Path, nargs="?")
    p.add_argument("--resume", type=Path, metavar="CAMPAIGN",
                   help="continue an existing campaign using its saved inputs and power reports")
    p.add_argument("--samples", type=int)
    p.add_argument("--seed", type=int)
    p.add_argument("--prepare-only", action="store_true")
    args = p.parse_args()
    campaign = args.resume.resolve() if args.resume else None
    run = (args.run_dir or (campaign.parent if campaign else DEFAULT_RUN)).resolve()
    if campaign and (run != campaign.parent or args.prepare_only or
                     args.samples is not None or args.seed is not None):
        p.error("--resume uses its parent run and saved stimulus; omit --prepare-only, --samples and --seed")
    samples = args.samples if args.samples is not None else 4096
    if samples < 16 or samples % 2:
        p.error("--samples must be even and >= 16")
    specs, route, baseline = preflight(run)
    if not args.prepare_only and not shutil.which("vivado"):
        p.error("Vivado required; source settings64.sh first")
    if campaign:
        meta = json.loads((campaign / "trace.json").read_text())
        memory = campaign / "inputs.mem"
        if (meta["model"] != "synthetic_w4_p8_pack50" or
                hashlib.sha256(memory.read_bytes()).hexdigest() != meta["sha256"]):
            raise ValueError("Campaign stimulus differs from trace.json")
        samples = meta["samples"]
        for name in CASES:
            dest = campaign / name
            if ((dest / "run.args").read_text().split() != ["5.0", str(samples), "-"] or
                    (dest / "tb_activity.sv").read_text() != bench(name, memory, samples)):
                raise ValueError(f"Saved testbench/window does not match campaign: {name}")
    else:
        campaign = Path(tempfile.mkdtemp(prefix="saif_w4_p8_", dir=run))
        seed = args.seed if args.seed is not None else 20261112
        memory, meta = trace(campaign, samples, seed)
        for name in CASES:
            dest = campaign / name
            dest.mkdir()
            emit_case(specs[name], dest)
            (dest / "tb_activity.sv").write_text(bench(name, memory, samples))
            (dest / "run.args").write_text(f"5.0 {samples} -\n")
    print(f"Campaign directory: {campaign}", flush=True)
    if args.prepare_only:
        return

    model = f"saif_w4_p8_pack50_{meta['sha256'][:16]}"
    summary = campaign / ("comparison.resume.csv" if args.resume else "comparison.csv")
    with summary.open("w", newline="") as f:
        for name in CASES:
            dest = campaign / name
            report = dest / "power_saif.rpt"
            saif = dest / "activity.saif"
            reuse = False
            if args.resume and report.is_file() and saif.is_file() and saif.stat().st_size:
                try:
                    power_row(route[name], report, model)
                    reuse = True
                except ValueError:
                    pass  # Incomplete report: rerun this candidate.
            mode = "check_w4_saif" if reuse else "prepared_w4"
            print(f"{name}: {mode}", flush=True)
            logfile = "vivado.resume.log.txt" if args.resume else "vivado.log.txt"
            with (dest / logfile).open("a") as log:
                subprocess.run(["vivado", "-mode", "batch", "-source", str(HERE / "run_activity.tcl"),
                                "-tclargs", mode, str(run), name, str(campaign)],
                               cwd=dest, stdout=log, stderr=subprocess.STDOUT, check=True)
            row = power_row(route[name], dest / "power_saif.rpt", model)
            dyn = float(row["dynamic_w"])
            vectorless = float(baseline[name]["dynamic_w"])
            if name == CASES[0]:
                soft = dyn
            row.update(vectorless_dynamic_w=vectorless,
                       saif_change_vs_vectorless_pct=100*(dyn/vectorless-1),
                       saif_saving_vs_soft_pct=100*(1-dyn/soft))
            if name == CASES[0]:
                writer = csv.DictWriter(f, fieldnames=list(row))
                writer.writeheader()
            writer.writerow(row)
            f.flush()
            print(f"{name}: {dyn:g} W", flush=True)
    if args.resume:
        summary.replace(campaign / "comparison.csv")


if __name__ == "__main__":
    main()
