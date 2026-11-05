#!/usr/bin/env python3
"""Compare measured same-throughput implementations from run_dse.tcl CSV."""
import argparse
import csv
from pathlib import Path

GROUPS = {
    4: ["soft_4x2", "overpack_4x2_fabric", "overpack_4x2_dsp_add", "multi_pack_4x2"],
    6: ["soft_6x2", "overpack_6x2_fabric", "overpack_6x2_dsp_add", "multi_pack_6x2",
        "dual_3x2_add", "dual_3x2_sub", "dual_3x2_hybrid"],
    8: ["soft_8x2", "overpack_8x2_fabric", "overpack_8x2_dsp_add", "multi_pack_8x2"],
}


def report(path, stage):
    rows = {}
    with Path(path).open(newline="") as stream:
        for row in csv.DictReader(stream):
            if row["stage"] == stage:
                if row["case"] in rows:
                    raise ValueError(f"Duplicate {stage} result: {row['case']}")
                rows[row["case"]] = row
    if not rows:
        raise ValueError(f"No {stage} rows in {path}")
    contexts = {(r["part"], float(r["period_ns"])) for r in rows.values()}
    if len(contexts) != 1:
        raise ValueError("Mixed parts or clock periods; compare one run at a time")
    part, period = next(iter(contexts))
    lines = [f"Measured {stage} comparison: {part}, {period:g} ns.", ""]
    for size, names in GROUPS.items():
        present = [name for name in names if name in rows]
        if not present:
            continue
        lines += [f"**{size} BG × 2 weights: {size*2} products per enabled cycle**", "",
                  "| Case | DSP | Slice | LUT | FF | CARRY4 | Setup ns | Hold ns | LUT vs soft |",
                  "|---|---:|---:|---:|---:|---:|---:|---:|---:|"]
        baseline = rows.get(f"soft_{size}x2")
        for name in present:
            r = rows[name]
            if int(r["products_per_cycle"]) != size * 2:
                raise ValueError(f"Throughput mismatch: {name}")
            delta = "NA" if baseline is None else f"{(int(r['lut_cells'])/int(baseline['lut_cells'])-1)*100:+.1f}%"
            values = [name, r["dsp48e1"], r.get("slice_sites", "NA"), r["lut_cells"],
                      r["ff_cells"], r["carry4"], r["setup_slack_ns"], r["hold_slack_ns"], delta]
            lines.append("| " + " | ".join(values) + " |")
        lines.append("")
        missing = [name for name in names if name not in rows]
        if missing:
            lines += ["Missing cases: " + ", ".join(missing), ""]
    if stage == "synth":
        lines += ["Slice is NA before placement. Use route results for physical resource/timing conclusions.", ""]
    violations = []
    for name, r in rows.items():
        for key in ["setup_slack_ns", "hold_slack_ns"]:
            if r[key] != "NA" and float(r[key]) < 0:
                violations.append(f"{name}: {key}={r[key]}")
    if violations:
        lines += ["Timing violations remain:", ""] + [f"- {v}" for v in violations]
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv")
    parser.add_argument("--stage", choices=["synth", "route"], default="route")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    text = report(args.csv, args.stage)
    if args.output:
        args.output.write_text(text)
    else:
        print(text, end="")
