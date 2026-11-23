#!/usr/bin/env python3
# Author: wolf111108
# 中文：用 RTL 实测计算周期比较理想传输与片上双缓冲写口限制。
# English: Schedule measured RTL tiles with ideal transfers or real SRAM port rates.
"""Model a single output block. All intervals are half-open [start, end)."""

import argparse
import json
from pathlib import Path


def beats(byte_count, bytes_per_cycle):
    return (byte_count + bytes_per_cycle - 1) // bytes_per_cycle


def schedule(metrics, mode, bandwidth, limit_ingress):
    """Fill alternating banks, compute in order, drain once, then write FP32."""
    p, c = metrics["p"], metrics["c"]
    result = metrics["mode"][mode]
    if bandwidth < 1:
        raise ValueError("Bandwidth must be a positive integer in bytes/cycle")
    if metrics["output_bytes"] != 4 * p * c:
        raise ValueError("Expected four output bytes for each P x C element")

    next_fill = next_compute = 0
    bank_free = [0, 0]
    schedule_rows = []
    logical_macs = 0
    for index, tile in enumerate(result["tiles"]):
        bank = index % 2
        k = tile["k"]
        input_bytes = k * (p + (c + 1) // 2)
        if tile["input_bytes"] != input_bytes:
            raise ValueError(f"Tile {index}: input bytes disagree with A8/W4 shape")
        transport = beats(input_bytes, bandwidth)
        fill_cycles = max(k, transport) if limit_ingress else transport
        # A single loader feeds one bank at a time. A bank remains occupied
        # until its previous compute command completes.
        fill_start = max(next_fill, bank_free[bank])
        next_fill = fill_start + fill_cycles
        compute_start = max(next_fill, next_compute)
        next_compute = compute_start + tile["compute_cycles"]
        bank_free[bank] = next_compute
        schedule_rows.append({
            "index": index, "bank": bank, "k": k, "input_bytes": input_bytes,
            "bus_cycles": transport, "fill_start": fill_start,
            "fill_end": next_fill, "compute_start": compute_start,
            "compute_end": next_compute,
        })
        logical_macs += p * c * k
    if not schedule_rows:
        raise ValueError("Expected at least one measured tile")

    # The consumer collects one block in a separate output buffer. Its
    # off-chip write starts after the measured drain has completed.
    drain_end = next_compute + result["drain_cycles"]
    write_cycles = beats(metrics["output_bytes"], bandwidth)
    finish = drain_end + write_cycles
    return {
        "tiles": schedule_rows, "input_bytes": sum(t["input_bytes"] for t in schedule_rows),
        "output_bytes": metrics["output_bytes"], "drain_start": next_compute,
        "drain_end": drain_end, "writeback_cycles": write_cycles,
        "total_cycles": finish, "logical_macs": logical_macs,
        "logical_macs_per_cycle": logical_macs / finish,
    }


def main():
    parser = argparse.ArgumentParser(description=(
        "Schedule RTL-measured K tiles for one A8/W4 output block. "
        "Bandwidth is shared between operands. FP32 writeback starts after drain."
    ))
    parser.add_argument("metrics", type=Path, help="metrics.json from the quick RTL regression")
    parser.add_argument("--bandwidth", type=int, default=384, metavar="B_PER_CYCLE")
    parser.add_argument("--mode", choices=["dense", "skip"], help="default: show both")
    parser.add_argument("--json", action="store_true", help="include per-tile schedule as JSON")
    args = parser.parse_args()
    try:
        metrics = json.loads(args.metrics.read_text(encoding="utf-8"))
        report = {
            "bandwidth_bytes_per_cycle": args.bandwidth,
            "writeback": "buffered_after_drain",
            "mode": {
                mode: {name: schedule(metrics, mode, args.bandwidth, native)
                       for name, native in (("ideal", False), ("native", True))}
                for mode in ([args.mode] if args.mode else ["dense", "skip"])
            },
        }
    except (OSError, KeyError, ValueError) as error:
        parser.exit(2, f"{parser.prog}: {error}\n")
    if args.json:
        print(json.dumps(report, indent=2))
        return
    print(f"Shared link: {args.bandwidth} B/cycle; FP32 writeback: buffered after drain")
    print("mode   ingress  first_fill  compute_end  drain_end  writeback  total_cycles  MAC/cycle")
    for mode, scenarios in report["mode"].items():
        for name, row in scenarios.items():
            print(f"{mode:6} {name:7} {row['tiles'][0]['fill_end']:10} "
                  f"{row['drain_start']:12} {row['drain_end']:10} "
                  f"{row['writeback_cycles']:10} {row['total_cycles']:13} "
                  f"{row['logical_macs_per_cycle']:10.3f}")


if __name__ == "__main__":
    main()
