"""Run a Phase P trace through the chipds direct-SRAM core on the machine holding the data."""
import argparse
from collections import Counter
from contextlib import ExitStack
from itertools import zip_longest
import csv
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

import numpy as np

from bg_injection import inject_shared_bg
from operands import Step, Trace, issue_count, signed_digits, tile_inputs
from rtl_replay import Replay
from stream_replay import StreamReplay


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


def derived_steps(steps, args, columns_per_group, bias, audit):
    """Transform each activation tile once across all output-channel tiles."""
    for step in steps:
        a = step.a.copy()
        for m0, repeat in columns_per_group.items():
            active = slice(m0, m0+args.p)
            tile, record = inject_shared_bg(step.a[active], args.target_bg_sparsity, args.seed, step.index, m0)
            a[active] = tile
            audit.append(dict(record, n_tiles=repeat))
        normal = step.normal
        if args.stage != "survey":
            # The capture's integer output belongs to the original A8. Keep the
            # step-specific masked weights and add its bias once in wide arithmetic.
            normal = (a.astype(np.int32) @ step.w.astype(np.int32).T).astype(np.int64) + bias
        yield Step(step.index, a, step.w, normal)


def report_injection(args, audit, out, report):
    # Count emission opportunities in the same units as PE issue_valid: one
    # per plane, K and output tile. Each changed A8 operand is counted once.
    total = sum(r["n_tiles"] * r["total_groups"] for r in audit)
    def by_plane(key):
        return [sum(r["n_tiles"] * r[key][g] for r in audit) for g in range(4)]
    before = by_plane("before_zero_groups_by_plane")
    after = by_plane("after_zero_groups_by_plane")
    if args.stage == "survey":
        dense, sparse = report["dense_issues"], report["predicted_sparse_issues"]
    else:
        dense = report["totals"]["dense"]["issued_groups"]
        sparse = report["totals"]["skip"]["issued_groups"]
    if dense != total or dense - sparse != sum(after):
        raise ValueError("Derived zero-pack audit disagrees with the replay issue counts")
    summary = dict(target_skip_fraction=args.target_bg_sparsity, seed=args.seed, rng="numpy.PCG64",
                   numpy_version=np.__version__, issue_opportunities=total,
                   native_zero_groups_by_plane=before, derived_zero_groups_by_plane=after,
                   native_skip_fraction=sum(before)/total, achieved_skip_fraction=sum(after)/total,
                   changed_a8_elements=sum(r["changed_elements"] for r in audit),
                   audit_file="bg_injection_audit.json")
    (out / summary["audit_file"]).write_text(json.dumps(dict(**summary, by_token_group=audit), indent=2) + "\n")
    report["bg_injection"] = summary


def survey(trace, p, c, steps, out):
    # Every C block uses the same A group and repeats its issue count.
    cols = (trace.n + c - 1) // c
    totals = [0, 0]
    writer = None
    with (out / "issue_prediction.csv").open("w", newline="") as f:
        for step in steps:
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


def tiles_for(args, steps, coords):
    for step in steps:
        for m0, n0 in coords:
            tile = tile_inputs(step, m0, n0, args.p, args.c)
            coord = dict(step=step.index, m0=m0, n0=n0, valid_m=tile.valid_m, valid_n=tile.valid_n)
            normal = step.normal[m0:m0+tile.valid_m, n0:n0+tile.valid_n]
            yield coord, tile, normal


def serialized_tiles(trace, args, steps, coords, runner):
    for coord, tile, normal in tiles_for(args, steps, coords):
        if args.architecture == "row32":
            records = runner.run_resident_tile(tile.a, tile.w)
            sums_by_mode = {r["mode"]: r["acc"].astype(np.int64) for r in records}
        else:
            sums, kept = zip(*(tile.plane(g) for g in range(4)))
            records = runner.run_tile(tile.a, tile.w, sums, kept)
            sums_by_mode = {mode: np.zeros((args.p, args.c), dtype=np.int64) for mode in ("dense", "skip")}
            for r in records:
                sums_by_mode[r["mode"]] += r["acc"].astype(np.int64) << (2*r["plane"])
        n0 = coord["n0"]
        bias = trace.bias[n0:n0+tile.valid_n]
        for mode, acc in sums_by_mode.items():
            if not np.array_equal(acc[:tile.valid_m, :tile.valid_n] + bias, normal):
                raise ValueError(f"Reconstructed {mode} output mismatch at {coord}")
        yield coord, records


def streaming_tiles(trace, args, steps, coords, runner):
    # Retain only the oracle (~4.4 MiB for the 560-tile capture) and coordinates.
    # A/W rows are spooled once and consumed by both simulator processes.
    references = []
    tile_coords = []

    def inputs():
        for coord, tile, normal in tiles_for(args, steps, coords):
            n0 = coord["n0"]
            expected = np.zeros((args.p, args.c), dtype=np.int32)
            # The selected reference includes bias for both captured and derived input.
            # Subtract in 64 bits before comparing to the core's pre-bias ACC32.
            expected[:tile.valid_m, :tile.valid_n] = normal.astype(np.int64) - trace.bias[n0:n0+tile.valid_n]
            references.append((expected, [issue_count(signed_digits(tile.a, g)) for g in range(4)]))
            tile_coords.append(coord)
            yield tile.a, tile.w

    runner.stage_tiles(inputs())
    for mode in ("dense", "skip"):
        print(f"{mode}: running {len(tile_coords)} output tiles in one simulation", flush=True)
        runner.run_mode(mode)
    # Exhaust both parsers, including their final EOF and completion checks.
    for coord, dense, skip in zip_longest(tile_coords, runner.records("dense", references),
                                         runner.records("skip", references)):
        if coord is None or dense is None or skip is None:
            raise ValueError("Stream output count differs from staged tile count")
        yield coord, (dense, skip)


def simulate(trace, args, steps, coords, out):
    repo = args.repo.resolve()
    head = subprocess.run(["git", "-C", str(repo), "rev-parse", "HEAD"],
                          capture_output=True, text=True)
    row32 = args.architecture == "row32"
    streaming = args.schedule == "streaming"
    runner_args = (repo, out / "sim", args.sim, args.p, args.c, args.k_max, args.lanes)
    if streaming:
        runner = StreamReplay(*runner_args, trace.k)
        measurements = streaming_tiles(trace, args, steps, coords, runner)
    else:
        runner = Replay(*runner_args)
        measurements = serialized_tiles(trace, args, steps, coords, runner)

    fields = ("issued_groups", "compute_cycles", "local_load_cycles",
              "drain_cycles", "end_to_end_cycles", "output_beats")
    if row32:
        fields += ("pe_group_shifts", "scale_loads", "pe_stall_cycles")
    if streaming:
        fields += ("load_compute_overlap_cycles", "load_drain_overlap_cycles", "load_unoverlapped_cycles")
    modes = ("dense", "skip")
    totals = {mode: dict.fromkeys(fields, 0) for mode in modes}
    boundaries = {mode: {} for mode in modes}
    tiles = valid_outputs = 0
    writer = plane_writer = None
    with ExitStack() as files:
        f = files.enter_context((out / "rtl_cycles.csv").open("w", newline=""))
        if row32:
            pf = files.enter_context((out / "rtl_plane_cycles.csv").open("w", newline=""))
        for coord, records in measurements:
            for record in records:
                mode = record["mode"]
                row = dict(**coord, mode=mode)
                if row32:
                    for cmd in record["planes"]:
                        plane_row = dict(**coord, mode=mode, plane=cmd["plane"],
                                         issued_groups=cmd["issued_groups"], compute_cycles=cmd["compute_cycles"])
                        if streaming:
                            plane_row.update(compute_start=cmd["compute_start"], compute_done=cmd["compute_done"])
                        plane_writer = write_row(plane_writer, pf, plane_row)
                else:
                    row = dict(**coord, plane=record["plane"], mode=mode)
                if streaming:
                    row.update({k: record[k] for k in ("tile_id", "bank", "load_start", "load_end", "compute_start",
                                                       "compute_done", "drain_start", "last_out", "drain_done")})
                    if tiles == 0:
                        boundaries[mode].update(first_load_start=record["load_start"],
                                                first_drain_done=record["drain_done"])
                    boundaries[mode]["last_drain_done"] = record["drain_done"]
                for key in fields:
                    row[key] = record[key]
                    totals[mode][key] += record[key]
                writer = write_row(writer, f, row)
            valid_outputs += coord["valid_m"] * coord["valid_n"]
            tiles += 1
            if (coord["m0"], coord["n0"]) == coords[-1]:
                f.flush()
                if row32:
                    pf.flush()
                print(f"step {coord['step']}: {len(coords)} output tile(s) passed in both modes", flush=True)

    metadata = {}
    if row32:
        metadata.update(sram_loads_per_mode=tiles, drains_per_mode=tiles,
                        dequant_exponent=0, output_positions_per_mode=tiles*args.p*args.c,
                        channels_per_lane=(args.c + args.lanes - 1) // args.lanes,
                        drain_order="ascending slot, descending token within each slot; "
                                    "channel = lane * channels_per_lane + slot, valid when channel < C",
                        pe_shift_event="pe_valid && dequant_ready shifts only the selected channel group",
                        output_beat_event="out_valid && out_ready",
                        scale_reuse="latch per-channel exponents on the first accepted token of each group "
                                    "and reuse them for all tokens in that group")
    if streaming:
        for mode, bounds in boundaries.items():
            elapsed = bounds["last_drain_done"] - bounds["first_load_start"] + 1
            if elapsed != totals[mode]["end_to_end_cycles"]:
                raise ValueError(f"{mode}: tile intervals do not sum to observed makespan")
            bounds["cold_tile_cycles"] = bounds["first_drain_done"] - bounds["first_load_start"] + 1
            bounds["mean_cycles_between_completions"] = (
                (bounds["last_drain_done"] - bounds["first_drain_done"]) / (tiles-1) if tiles > 1 else None)
        metadata["stream_timing"] = boundaries
    speedup_name = "streaming_core_speedup" if streaming else "serialized_core_speedup"
    metadata[speedup_name] = totals["dense"]["end_to_end_cycles"] / totals["skip"]["end_to_end_cycles"]
    return dict(simulator=args.sim, dut="v2_gemm_core/direct local SRAM", **metadata,
                schedule=args.schedule, simulator_runs_per_mode=1 if streaming else (tiles if row32 else 4*tiles),
                dsp_model="behavioral", output_backpressure=False, local_git_head=head.stdout.strip(),
                source_sha256=artifacts(repo, runner.top), k_max=args.k_max, output_tiles=tiles,
                unique_outputs_checked_per_mode=valid_outputs, plane_commands_per_mode=4*tiles,
                totals=totals,
                measured_skip_fraction=1-totals["skip"]["issued_groups"]/totals["dense"]["issued_groups"],
                compute_speedup=totals["dense"]["compute_cycles"]/totals["skip"]["compute_cycles"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=("survey", "smoke", "full"))
    parser.add_argument("--repo", type=Path, default=Path.cwd(), help="local chipds checkout")
    parser.add_argument("--trace", type=Path, help="trace directory (default: Phase P trace under --repo/data)")
    parser.add_argument("--sim", choices=("vcs", "verilator", "iverilog"), default="vcs")
    parser.add_argument("--architecture", choices=("scalar", "row32"), default="row32",
                        help="row32 continuous replay (default), or the original scalar baseline")
    parser.add_argument("--schedule", choices=("streaming", "serialized"),
                        help="row32 defaults to streaming with alternating SRAM banks; scalar uses serialized")
    parser.add_argument("--lanes", type=int, help="row32 dequantizers and results per beat (default: 32)")
    parser.add_argument("--p", type=int, default=8)
    parser.add_argument("--c", type=int, default=256)
    parser.add_argument("--k-max", type=int, default=768)
    parser.add_argument("--steps", type=int, nargs="+", help="default: step 0 for smoke, all otherwise")
    parser.add_argument("--target-bg-sparsity", type=float, metavar="FRACTION",
                        help="derive A8 by zeroing shared RTL digit packs to a target in [0,1]")
    parser.add_argument("--seed", type=int, default=42,
                        help="random seed used only for derived BG-zeroed input (default: 42)")
    parser.add_argument("--out", type=Path, help="new directory; otherwise create a unique build directory")
    args = parser.parse_args()
    if args.target_bg_sparsity is not None and not 0 <= args.target_bg_sparsity <= 1:
        parser.error("--target-bg-sparsity must be a finite fraction in [0,1]")
    if args.seed < 0:
        parser.error("--seed must be a nonnegative integer")
    if args.schedule is None:
        args.schedule = "streaming" if args.architecture == "row32" else "serialized"
    if args.schedule == "streaming" and args.architecture != "row32":
        parser.error("--schedule streaming requires --architecture row32")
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
    steps = trace.iter_steps(selected)
    coords = origins(args.stage, trace.m, trace.n, args.p, args.c)
    audit = []
    if args.target_bg_sparsity is None:
        report.update(input_variant="captured", reference_kind="captured_normal_i32")
    else:
        report.update(input_variant="synthetic_bg_zeroed", reference_kind="derived_a8_w4_plus_bias")
        steps = derived_steps(steps, args, Counter(m0 for m0, _ in coords), trace.bias, audit)
    if args.stage == "survey":
        report.update(survey(trace, args.p, args.c, steps, out))
    else:
        report.update(simulate(trace, args, steps, coords, out))
    if args.target_bg_sparsity is not None:
        report_injection(args, audit, out, report)
    report["status"] = "PASS"
    (out / "summary.json").write_text(json.dumps(report, indent=2) + "\n")
    for key in ("predicted_skip_fraction", "measured_skip_fraction", "compute_speedup", "streaming_core_speedup", "serialized_core_speedup"):
        if key in report:
            print(f"{key} = {report[key]:.6f}")
    print(f"PASS {out / 'summary.json'}")


if __name__ == "__main__":
    main()
