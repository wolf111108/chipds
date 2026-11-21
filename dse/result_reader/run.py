"""Compare three P8/C256 result readers on a VC709 with a 5 ns clock."""
import argparse
import csv
from datetime import datetime
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
VARIANTS = ("whole_shift", "global_mux", "grouped_pipe")


def read(path):
    return path.read_text(errors="replace") if path.is_file() else ""


def table_cells(text, label):
    for line in text.splitlines():
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) >= 2 and cells[0] == label:
            return cells
    return []


def resource(text, label):
    cells = table_cells(text, label)
    return int(cells[1].replace(",", "")) if cells else None


def wns(text):
    data = re.search(r"^\s*WNS\(ns\)[^\n]*\n[ \t-]+\n\s*([-+]?\d+\.\d+)", text, re.M)
    return float(data.group(1)) if data else None


def point_metrics(folder):
    state = read(folder / "state.txt").strip() or "not started"
    if (folder / "error.txt").exists():
        state += " failed"
    row = dict(variant=folder.name, state=state)
    for stage in ("opt", "placed", "physopt", "routed"):
        util = read(folder / (stage + "_util.rpt"))
        timing = read(folder / (stage + "_timing.rpt"))
        # A failed/interrupted route can leave partial reports.
        if stage == "routed" and state != "complete":
            util = timing = ""
        row[stage + "_lut"] = resource(util, "Slice LUTs")
        row[stage + "_ff"] = resource(util, "Register as Flip Flop")
        row[stage + "_wns_ns"] = wns(timing)
    congestion = read(folder / "placed_congestion.rpt")
    windows = re.findall(
        r"^\s*\|\s*(North|East|South|West)\s*\|\s*(\d+)\s*\|\s*(\d+(?:\.\d+)?)%\s*\|",
        congestion, re.I | re.M)
    row["place_max_level"] = max((int(level) for _, level, _ in windows), default=None)
    row["place_peak_pct"] = max((float(pct) for _, _, pct in windows), default=None)
    for side in ("north", "east", "south", "west"):
        row["place_" + side + "_pct"] = max(
            (float(pct) for name, _, pct in windows if name.lower() == side), default=None)
    return row


def summarize(out):
    rows = [point_metrics(out / variant) for variant in VARIANTS]
    with (out / "summary.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)
    keys = ("variant", "state", "placed_lut", "placed_ff", "place_peak_pct",
            "physopt_wns_ns", "routed_lut", "routed_ff", "routed_wns_ns")
    print("\t".join(keys))
    for row in rows:
        print("\t".join("—" if row[k] is None else str(row[k]) for k in keys))
    print(out / "summary.csv", flush=True)
    # In particular, a negative (measured) WNS is a valid DSE result.
    return all(row["state"] == "complete" and all(
        row[k] is not None for k in ("routed_lut", "routed_ff", "routed_wns_ns")
    ) for row in rows)


def implement(scope, out):
    vivado = shutil.which("vivado")
    if not vivado:
        raise SystemExit("Vivado is missing from PATH. Source settings64.sh first.")
    out.mkdir(parents=True, exist_ok=True)
    if any(out.iterdir()):
        raise SystemExit("Choose a fresh --out directory; existing results: " + str(out))
    print("Reports:", out, flush=True)
    for variant in VARIANTS:
        folder = out / variant
        folder.mkdir()
        print(scope, variant, flush=True)
        command = [vivado, "-mode", "batch", "-source", str(HERE / "implement.tcl"),
                   "-tclargs", scope, variant]
        with (folder / "console.log").open("w") as stream:
            result = subprocess.run(command, cwd=folder, stdout=stream, stderr=subprocess.STDOUT)
        if result.returncode and not (folder / "error.txt").exists():
            (folder / "error.txt").write_text(f"Vivado exited {result.returncode}; see console.log\n")
        complete = summarize(out)
    return complete


def simulate():
    with tempfile.TemporaryDirectory() as temp:
        image = Path(temp) / "tb.vvp"
        for p, c in ((8, 256), (4, 48), (2, 16)):
            subprocess.run([
                "iverilog", "-g2012", "-Irtl_v2", f"-DV2_P={p}", f"-DV2_C={c}",
                "-s", "tb_reader", "-o", image, "rtl_v2/output/result_reader.v",
                HERE / "reader_variants.sv", HERE / "tb_reader.sv"
            ], cwd=ROOT, check=True)
            subprocess.run(["vvp", image], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("sim", help="check all three readers with Icarus")
    impl = sub.add_parser("impl", help="run three serial Vivado implementations")
    impl.add_argument("--scope", choices=("reader", "npu"), default="reader")
    impl.add_argument("--out", type=Path, help="fresh directory for this comparison")
    report = sub.add_parser("report", help="regenerate a completed or partial comparison")
    report.add_argument("directory", type=Path)
    args = parser.parse_args()
    if args.command == "sim":
        simulate()
    elif args.command == "report":
        if not args.directory.is_dir():
            parser.error("missing results directory")
        raise SystemExit(0 if summarize(args.directory.resolve()) else 1)
    else:
        default = ROOT / "build/reader_dse" / (args.scope + datetime.now().strftime("_%Y%m%d_%H%M%S"))
        raise SystemExit(0 if implement(args.scope, (args.out or default).resolve()) else 1)
