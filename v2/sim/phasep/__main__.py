"""Run a Phase P trace through the chipds direct-SRAM core on the machine holding the data."""
import argparse
from contextlib import ExitStack
import csv
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

import numpy as np

from operands import Trace, issue_count, signed_digits, tile_inputs
from rtl_replay import Replay


def artifacts(root, bench):
    """Fingerprint the actual local TB, simulator driver and RTL, including local edits."""
    filelist = root / "v2/rtl/files.f"
    names = ["v2/rtl/files.f", f"v2/sim/quick/{bench}.sv", "v2/sim/quick/profile.py"]
    if bench == "tb_v2_row_gemm":
        names.append("v2/sim/quick/row_profile.py")
    names.extend(line.strip() for line in filelist.read_text().splitlines()
                 if line.strip() and not line.lstrip().startswith(("#", "//")))
    return {name: hashlib.sha256((root / name).read_bytes()).hexdigest() for name in names}


def write_row(writer, file, row):
    if writer is None:
        writer = csv.DictWriter(file, fieldnames=list(row))
        writer.writeheader()
    writer.writerow(row)
    return writer


def survey(trace, p, c, selected, out):
    # Every C block uses the same A group and repeats its issue count.
    cols = (trace.n + c - 1) // c
    totals = [0, 0]
    writer = None
    with (out / "issue_prediction.csv").open("w", newline="") as f:
        for step in trace.iter_steps(selected):
            for m0 in range(0, trace.m, p):
                a = step.a[m0:m0 + p]
                for g in range(4):
                    keep = issue_count(signed_digits(a, g))
                    dense, kept = trace.k * cols, keep * cols
                    row = dict(step=step.index, plane=g, m0=m0, active_tokens=len(a),
                               n_tiles=cols, dense_issues=dense, predicted_sparse_issues=kept,
                               predicted_skip_fraction=1 - kept / dense)
                    writer = write_row(writer, f, row)
                    totals[0] += dense
                    totals[1] += kept
    return dict(dense_issues=totals[0], predicted_sparse_issues=totals[1],
                predicted_skip_fraction=1 - totals[1] / totals[0])


def origins(stage, m, n, p, c):
    if stage == "smoke":
        return list(dict.fromkeys([(0, 0), ((m-1)//p*p, (n-1)//c*c)]))
    return [(i, j) for i in range(0, m, p) for j in range(0, n, c)]


def simulate(trace, args, selected, out):
    repo = args.repo.resolve()
    head = subprocess.run(["git", "-C", str(repo), "rev-parse", "HEAD"],
                          capture_output=True, text=True)
    runner = Replay(repo, out / "sim", args.sim, args.p, args.c, args.k_max, args.lanes)
    sources = artifacts(repo, runner.top)
    row32 = args.architecture == "row32"
    modes = ("dense", "skip")
    fields = ("issued_groups", "compute_cycles", "local_load_cycles",
              "drain_cycles", "end_to_end_cycles", "output_beats")
    if row32:
        fields += ("pe_group_shifts", "scale_loads", "pe_stall_cycles")
    totals = {mode: dict.fromkeys(fields, 0) for mode in modes}
    coords = origins(args.stage, trace.m, trace.n, args.p, args.c)
    valid_outputs = 0
    tiles = 0
    writer = None
    with ExitStack() as files:
        f = files.enter_context((out / "rtl_cycles.csv").open("w", newline=""))
        if row32:
            pf = files.enter_context((out / "rtl_plane_cycles.csv").open("w", newline=""))
            plane_writer = None
        for step in trace.iter_steps(selected):
            for m0, n0 in coords:
                tile = tile_inputs(step, m0, n0, args.p, args.c)
                coord = dict(step=step.index, m0=m0, n0=n0, valid_m=tile.valid_m, valid_n=tile.valid_n)
                if row32:
                    records = runner.run_resident_tile(tile.a, tile.w)
                    combined = {}
                else:
                    sums, kept = zip(*(tile.plane(g) for g in range(4)))
                    records = runner.run_tile(tile.a, tile.w, sums, kept)
                    combined = {mode: np.zeros((args.p, args.c), dtype=np.int64) for mode in modes}
                for record in records:
                    mode = record["mode"]
                    metrics = {key: record[key] for key in fields}
                    if row32:
                        combined[mode] = record["acc"].astype(np.int64)
                        for command in record["planes"]:
                            plane_row = dict(**coord, mode=mode, plane=command["plane"],
                                             issued_groups=command["issued_groups"],
                                             compute_cycles=command["compute_cycles"])
                            plane_writer = write_row(plane_writer, pf, plane_row)
                        row = dict(**coord, mode=mode, **metrics)
                    else:
                        g = record["plane"]
                        combined[mode] += record["acc"].astype(np.int64) << (2*g)
                        row = dict(**coord, plane=g, mode=mode, **metrics)
                    writer = write_row(writer, f, row)
                    for key, value in metrics.items():
                        totals[mode][key] += value
                m1, n1 = m0 + tile.valid_m, n0 + tile.valid_n
                for mode in modes:
                    result = combined[mode][:tile.valid_m, :tile.valid_n] + trace.bias[n0:n1]
                    if not np.array_equal(result, step.normal[m0:m1, n0:n1]):
                        raise ValueError(f"Reconstructed {mode} output mismatch at step {step.index}, "
                                         f"tile origin ({m0}, {n0})")
                valid_outputs += tile.valid_m * tile.valid_n
                tiles += 1
                f.flush()
                if row32:
                    pf.flush()
            print(f"step {step.index}: {len(coords)} output tile(s) passed in both modes", flush=True)
    metadata = {}
    if row32:
        metadata.update(sram_loads_per_mode=tiles, drains_per_mode=tiles,
                        dequant_exponent=0, output_positions_per_mode=tiles*args.p*args.c,
                        drain_order="ascending channel group, descending token within each group",
                        pe_shift_event="pe_valid && dequant_ready shifts only the selected channel group",
                        output_beat_event="out_valid && out_ready",
                        scale_reuse="latch per-channel exponents on the first accepted token of each group "
                                    "and reuse them for all tokens in that group")
    return dict(simulator=args.sim, dut="v2_gemm_core/direct local SRAM", **metadata,
                dsp_model="behavioral", output_backpressure=False, local_git_head=head.stdout.strip(),
                source_sha256=sources, k_max=args.k_max, output_tiles=tiles,
                unique_outputs_checked_per_mode=valid_outputs, plane_commands_per_mode=4*tiles,
                totals=totals,
                measured_skip_fraction=1-totals["skip"]["issued_groups"]/totals["dense"]["issued_groups"],
                compute_speedup=totals["dense"]["compute_cycles"]/totals["skip"]["compute_cycles"],
                serialized_core_speedup=totals["dense"]["end_to_end_cycles"]/totals["skip"]["end_to_end_cycles"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("survey", "smoke", "full"))
    parser.add_argument("--repo", type=Path, default=Path.cwd(), help="local chipds checkout")
    parser.add_argument("--trace", type=Path, help="trace directory (default: Phase P trace under --repo/data)")
    parser.add_argument("--sim", choices=("vcs", "verilator", "iverilog"), default="vcs")
    parser.add_argument("--architecture", choices=("scalar", "row32"), default="scalar",
                        help="scalar baseline, or in-core four-plane accumulation and vector drain")
    parser.add_argument("--lanes", type=int, help="row32 dequantizers and results per beat (default: 32)")
    parser.add_argument("--p", type=int, default=8)
    parser.add_argument("--c", type=int, default=256)
    parser.add_argument("--k-max", type=int, default=768)
    parser.add_argument("--steps", type=int, nargs="+", help="default: step 0 for smoke, all otherwise")
    parser.add_argument("--out", type=Path, help="new directory; otherwise create a unique build directory")
    args = parser.parse_args()
    if args.p < 2 or args.p % 2 or args.c < 1 or not 1 <= args.k_max <= 768:
        parser.error("Expected even P >= 2, positive C, and 1 <= K_MAX <= 768")
    if args.architecture == "row32" and args.lanes is None:
        args.lanes = 32
    if args.lanes is not None and (args.architecture != "row32" or args.lanes < 2):
        parser.error("--lanes requires --architecture row32 and at least two lanes")
    default_trace = args.repo / "data/2026-11-24_phaseP_expert-gate-inputs/trace"
    trace_dir = (args.trace or default_trace).resolve()
    trace = Trace(trace_dir)
    if trace.k > args.k_max:
        parser.error("This driver issues one K tile per plane; K in the capture exceeds --k-max")
    selected = args.steps if args.steps is not None else ([0] if args.stage == "smoke" else list(range(trace.num_steps)))
    if any(i not in range(trace.num_steps) for i in selected) or len(set(selected)) != len(selected):
        parser.error("Expected distinct step indices within the trace")
    if args.out:
        out = args.out.resolve()
        out.mkdir(parents=True, exist_ok=False)
    else:
        build = args.repo.resolve() / "build"
        build.mkdir(parents=True, exist_ok=True)
        out = Path(tempfile.mkdtemp(prefix=f"phasep-{args.stage}-", dir=build))
    print(f"{args.stage} output: {out}", flush=True)
    report = dict(stage=args.stage, steps=selected, shape_M_K_N=[trace.m, trace.k, trace.n],
                  p=args.p, c=args.c, manifest_sha256=hashlib.sha256((trace_dir/"manifest.json").read_bytes()).hexdigest())
    report["architecture"] = args.architecture
    if args.architecture == "row32":
        report["lanes"] = args.lanes
    if args.stage == "survey":
        report.update(survey(trace, args.p, args.c, selected, out))
    else:
        report.update(simulate(trace, args, selected, out))
    report["status"] = "PASS"
    (out / "summary.json").write_text(json.dumps(report, indent=2) + "\n")
    for key in ("predicted_skip_fraction", "measured_skip_fraction", "compute_speedup", "serialized_core_speedup"):
        if key in report:
            print(f"{key} = {report[key]:.6f}")
    print(f"PASS {out / 'summary.json'}")


if __name__ == "__main__":
    main()
