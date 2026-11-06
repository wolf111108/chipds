#!/usr/bin/env python3
"""Compare measured same-throughput implementations from run_dse.tcl CSV."""
import argparse
import csv
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
import re

GROUPS = {
    4: ["soft_4x2", "overpack_4x2_fabric", "overpack_4x2_dsp_add", "multi_pack_4x2"],
    6: ["soft_6x2", "overpack_6x2_fabric", "overpack_6x2_dsp_add", "multi_pack_6x2",
        "dual_3x2_add", "dual_3x2_sub", "dual_3x2_hybrid"],
    8: ["soft_8x2", "overpack_8x2_fabric", "overpack_8x2_dsp_add", "multi_pack_8x2",
        "dual_4x2_add", "dual_4x2_fabric"],
}

# Public table labels use 2xN; RTL uses N BG rows x 2 weight columns.
THROUGHPUTS = [4, 6, 8, 12, 16]
PACKING_SIZES = [2, 3, 4, 6, 8]
SOFT_CASES = {4: "soft_2x2", 6: "soft_3x2", 8: "soft_4x2",
              12: "soft_6x2", 16: "soft_8x2"}
MATRIX_CASES = {
    (4, 2): ["pack_2x2"],
    (6, 3): ["overpack_a_fabric", "overpack_a_dsp_add", "overpack_a_dsp_sub",
             "overpack_b_fabric", "overpack_b_dsp_add"],
    (8, 2): ["multi_pack_4x2"],
    (8, 4): ["overpack_4x2_fabric", "overpack_4x2_dsp_add"],
    (12, 2): ["multi_pack_6x2"],
    (12, 3): ["dual_3x2_add", "dual_3x2_sub"],
    (12, 6): ["overpack_6x2_fabric", "overpack_6x2_dsp_add"],
    (16, 2): ["multi_pack_8x2"],
    (16, 4): ["dual_4x2_add", "dual_4x2_fabric"],
    (16, 8): ["overpack_8x2_fabric", "overpack_8x2_dsp_add"],
}


def matrix_report(paths, require_complete=False):
    """Read measured route resources; never multiply a single-block estimate."""
    rows = {}
    contexts = set()
    expected = {name for names in MATRIX_CASES.values() for name in names}
    expected.update(SOFT_CASES.values())
    for path in map(Path, paths):
        with path.open(newline="") as stream:
            for source in csv.DictReader(stream):
                if source["stage"] != "route" or source["case"] not in expected:
                    continue
                r = dict(source)
                contexts.add((r["part"], Decimal(r["period_ns"])))
                slices = r.get("slice_sites", "NA")
                if slices in {"", "NA"}:
                    # Legacy CSV omitted Slice. Read the exact Used/Slice row.
                    utilization = path.parent / r["case"] / "utilization_route.rpt"
                    if utilization.exists():
                        match = re.search(r"^\|\s*Slice\s*\|\s*([\d,]+)\s*\|",
                                          utilization.read_text(), re.MULTILINE)
                        if match:
                            slices = match[1].replace(",", "")
                r["slice_sites"] = None if slices in {"", "NA"} else int(slices)
                r["products_per_cycle"] = int(r["products_per_cycle"])
                r["dsp48e1"] = int(r["dsp48e1"])
                for field in ["setup_slack_ns", "hold_slack_ns"]:
                    r[field] = None if r[field] in {"", "NA"} else Decimal(r[field])
                # Merge only identical measured values for a duplicated case.
                keys = ["part", "period_ns", "products_per_cycle", "dsp48e1",
                        "slice_sites", "setup_slack_ns", "hold_slack_ns"]
                previous = rows.get(r["case"])
                if previous and any(previous[k] != r[k] for k in keys):
                    raise ValueError(f"Conflicting results for {r['case']}; choose one run")
                rows[r["case"]] = r
    if not rows:
        raise ValueError("No matrix route results found; use route CSV, not synth CSV")
    if len(contexts) != 1:
        raise ValueError("Mixed parts or clock periods in matrix inputs")
    missing = sorted(name for name in expected
                     if name not in rows or rows[name]["slice_sites"] is None)
    if require_complete and missing:
        raise ValueError("Missing measured Slice results: " + ", ".join(missing))
    part, period = next(iter(contexts))
    lines = [f"器件：{part}；目标周期：{period} ns；统计阶段：route。", "",
             "每格选取所提供候选中 Slice 最少的一版；负 Reduce 表示增加。", "",
             "| 同吞吐比较 | soft Slice | " + " | ".join(
                 f"2×{n} packing / Slice Reduce" for n in PACKING_SIZES) + " |",
             "|---|---:|" + "---:|" * len(PACKING_SIZES)]
    selected = []
    for throughput in THROUGHPUTS:
        soft = rows.get(SOFT_CASES[throughput])
        if soft and (soft["products_per_cycle"] != throughput or soft["dsp48e1"] != 0):
            raise ValueError(f"Invalid soft baseline: {soft['case']}")
        baseline = soft["slice_sites"] if soft else None
        cells = [f"{throughput} 乘积/拍", str(baseline) if baseline is not None else "待测"]
        if soft and baseline is not None:
            selected.append((f"{throughput}/soft", soft))
        for size in PACKING_SIZES:
            names = MATRIX_CASES.get((throughput, size))
            if names is None:
                if throughput % (2 * size) == 0:
                    raise ValueError(f"Missing composition mapping: {throughput}, {size}")
                cells.append("—")
                continue
            candidates = [rows[name] for name in names
                          if name in rows and rows[name]["slice_sites"] is not None]
            for r in candidates:
                if (r["products_per_cycle"] != throughput or
                        r["dsp48e1"] != throughput // (2 * size)):
                    raise ValueError(f"Throughput or DSP mismatch: {r['case']}")
            if not candidates:
                cells.append("待测")
                continue
            chosen = min(candidates, key=lambda r: (r["slice_sites"], r["case"]))
            slices = chosen["slice_sites"]
            if baseline is None:
                reduce = "待计算"
            elif baseline <= 0:
                raise ValueError(f"Non-positive soft Slice: {soft['case']}")
            else:
                percent = (Decimal(baseline - slices) * 100 / Decimal(baseline)).quantize(
                    Decimal("0.1"), rounding=ROUND_HALF_UP)
                reduce = f"**{percent:.1f}%**"
            setup_fail = chosen["setup_slack_ns"] is not None and chosen["setup_slack_ns"] < 0
            cells.append(f"{slices} / {reduce}" + ("†" if setup_fail else ""))
            selected.append((f"{throughput}/2×{size}", chosen))
        lines.append("| " + " | ".join(cells) + " |")
    lines += ["", "—：非整组倍数，需混合或屏蔽；待测：缺少实际布线后数据。",
              "†：选中方案 setup 未通过当前目标频率。Hold 状态另列于下表。", "",
              "| 格子 | 实际选中模块 | DSP | Slice | Setup ns | Hold ns |",
              "|---|---|---:|---:|---:|---:|"]
    for label, r in selected:
        values = [label, r["case"], r["dsp48e1"], r["slice_sites"],
                  r["setup_slack_ns"], r["hold_slack_ns"]]
        lines.append("| " + " | ".join("NA" if v is None else str(v) for v in values) + " |")
    if any(r["hold_slack_ns"] is not None and r["hold_slack_ns"] < 0 for _, r in selected):
        lines += ["", "存在负 hold slack；以上资源测量不代表时序已经闭合。"]
    if missing:
        lines += ["", "尚缺候选数据：" + ", ".join(missing)]
    return "\n".join(lines) + "\n"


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
    parser.add_argument("csv", nargs="+")
    parser.add_argument("--stage", choices=["synth", "route"], default="route")
    parser.add_argument("--format", choices=["groups", "matrix"], default="groups")
    parser.add_argument("--require-complete", action="store_true",
                        help="Matrix: fail if any expected candidate lacks measured Slice")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.format == "matrix":
        if args.stage != "route":
            parser.error("Matrix comparison requires --stage route")
        text = matrix_report(args.csv, args.require_complete)
    else:
        if len(args.csv) != 1:
            parser.error("Grouped comparison takes one CSV; use --format matrix for merging")
        text = report(args.csv[0], args.stage)
    if args.output:
        args.output.write_text(text)
    else:
        print(text, end="")
