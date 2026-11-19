#!/usr/bin/env python3
"""Compare the W4 r2c3 baseline, zero gating, and source-side weight isolation."""
import argparse
import csv
import hashlib
import json
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

from activity import power_row
from generate import HERE, ROOT, emit_case
from run_w4_saif import bench

BASE = "bg4_a8c256_r2c3"
GATED = BASE + "_g"
HOLD = GATED + "_hold"
PART = "xc7vx690tffg1761-2"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def route_row(directory, name):
    with (directory / "summary.csv").open() as f:
        rows = [r for r in csv.DictReader(f) if r["case"] == name and r["stage"] == "route"]
    if len(rows) != 1:
        raise ValueError(f"{directory}: expected one routed row for {name}")
    row = rows[0]
    if (row["part"] != PART or float(row["period_ns"]) != 5 or
            int(row["products_per_cycle"]) != 2048 or int(row["dsp48e1"]) != 340 or
            (directory / name / "route.dcp").stat().st_size == 0):
        raise ValueError(f"Invalid 200 MHz r2c3 route for {name}")
    return row


def prepare(source, work):
    manifest = json.loads((source.parent / "manifest.json").read_text())
    for path, digest in manifest["source_sha256"].items():
        if sha(ROOT / path) != digest:
            raise ValueError(f"Baseline manifest source mismatch: {path}")
    base, = (s for s in manifest["cases"] if s["name"] == BASE)
    if (base["wb"], base["r"], base["c"], base["gate"], base["boundary"]) != (4, 8, 256, 0, "products"):
        raise ValueError("Expected the ungated W4 products baseline")
    route_row(source.parent, BASE)
    meta = json.loads((source / "trace.json").read_text())
    memory = source / "inputs.mem"
    if (sha(memory) != meta["sha256"] or meta["model"] != "synthetic_w4_p8_pack50" or
            meta["warmup_cycles"] != 64 or meta["zero_packs"] * 2 != meta["samples"]):
        raise ValueError("Expected the original 50% zero-pack W4 trace")
    for file in ("inputs.mem", "trace.json"):
        shutil.copyfile(source / file, work / file)
    memory = work / "inputs.mem"
    gated = dict(base, name=GATED, top=GATED, gate=1)
    hold = dict(gated, name=HOLD, top=HOLD, core=GATED, weight_hold=True)
    files = ["run_w4_lowpower.py", "run_dse.tcl", "run_activity.tcl", "run_w4_saif.py",
             "activity.py", HOLD + ".sv"]
    hashes = dict(manifest["source_sha256"])
    hashes.update({str((HERE / f).relative_to(ROOT)): sha(HERE / f) for f in files})
    for spec in (base, gated, hold):
        name = spec["name"]
        dest = work / name
        dest.mkdir()
        if name == HOLD:
            emit_case(gated, dest)
            shutil.copyfile(HERE / (name + ".sv"), dest / (name + ".sv"))
        else:
            emit_case(spec, dest)
        (dest / "tb_activity.sv").write_text(bench(name, memory, meta["samples"]))
        core = spec.get("core", "-")
        (dest / "run.args").write_text(f"5.0 {meta['samples']} {core}\n")
        (dest / "manifest.json").write_text(json.dumps(dict(
            schema=1, source_sha256=hashes, cases=[spec], baseline=str(source.parent),
            stimulus_sha256=meta["sha256"]), indent=2) + "\n")
        fields = [name, "array", "products", 4, 8, 256, 2048, 340, spec["soft_products"], spec["gate"], core]
        (dest / "cases.tsv").write_text("\t".join(map(str, fields)) + "\n")
    return meta


def vivado(dest, script, *args):
    with (dest / (script.stem + ".log")).open("w") as log:
        subprocess.run(["vivado", "-mode", "batch", "-source", str(script), "-tclargs",
                        *map(str, args)], cwd=dest, stdout=log, stderr=subprocess.STDOUT, check=True)


def measure(source, work, meta):
    summary = work / "comparison.csv"
    with summary.open("w", newline="") as f:
        for name in (BASE, GATED, HOLD):
            dest = work / name
            routed = source.parent if name == BASE else dest / "implementation"
            if name != BASE:
                vivado(dest, HERE / "run_dse.tcl", dest, name, "5.0", "route", PART, routed)
                with (routed / "failures.csv").open() as failures:
                    if list(csv.DictReader(failures)):
                        raise RuntimeError(f"Route failed: see {routed / name / 'failure.txt'}")
            route = route_row(routed, name)
            vivado(dest, HERE / "run_activity.tcl", "prepared_w4", routed, name, work)
            report = dest / "power_saif.rpt"
            row = power_row(route, report, "saif_w4_p8_pack50_" + meta["sha256"][:16])
            dynamic = float(row["dynamic_w"])
            if name == BASE:
                baseline = dynamic
            if name == GATED:
                gated_dynamic = dynamic
            row["saving_vs_gated_pct"] = (round(100 * (1 - dynamic / gated_dynamic), 3)
                                          if name == HOLD else "")
            row["saving_vs_r2c3_pct"] = round(100 * (1 - dynamic / baseline), 3)
            row["timing_met"] = min(float(route[k]) for k in ("setup_slack_ns", "hold_slack_ns")) >= 0
            for k in ("lut_cells", "ff_cells", "slice_sites"):
                row[k] = route[k]
            report_text = report.read_text()
            for label in ("Clocks", "Signals", "Logic", "DSPs"):
                match = re.search(r"^\s*\|\s*" + label + r"\s*\|\s*(<?\s*[\d.]+)\s*\|",
                                  report_text, re.M)
                row[label.lower() + "_w"] = match[1].strip() if match else ""
            if name == BASE:
                writer = csv.DictWriter(f, fieldnames=list(row))
                writer.writeheader()
            writer.writerow(row)
            f.flush()
            print(f"{name}: {dynamic:.3f} W", flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("source_campaign", type=Path, help="original compare/saif_w4_p8_* directory")
    p.add_argument("--prepare-only", action="store_true")
    args = p.parse_args()
    if not args.prepare_only and not shutil.which("vivado"):
        p.error("Vivado required; source settings64.sh first")
    source = args.source_campaign.resolve(strict=True)
    work = Path(tempfile.mkdtemp(prefix="saif_w4_r2c3_", dir=source.parent))
    print(f"Campaign directory: {work}", flush=True)
    meta = prepare(source, work)
    if not args.prepare_only:
        measure(source, work, meta)


if __name__ == "__main__":
    main()
