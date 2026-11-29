#!/usr/bin/env python3
"""Recompute manuscript numbers from frozen evidence; never run a new RTL job.

Every output distinguishes recorded RTL, routed EDA, structural arithmetic,
analytical prediction, and explicitly assumed system scenarios.
"""
from pathlib import Path
import csv
import hashlib
import itertools
import json
import math
import re

PAPER = Path(__file__).resolve().parents[1]
RAW = PAPER / "data" / "raw"
FCLK = 200_000_000

def read_csv(name):
    with (RAW / name).open(encoding="utf-8", newline="") as stream:
        return list(csv.DictReader(stream))

def selected(rows, gbps, mode):
    return next(r for r in rows if float(r["gbps"]) == gbps and r["mode"] == mode)

def resource(name, row):
    text = (RAW / name).read_text()
    match = re.search(r"^\|\s*" + re.escape(row) + r"\s*\|\s*(\d+)\s*\|", text, re.M)
    if match is None:
        raise ValueError(f"Missing resource {row} in {name}")
    return int(match.group(1))

def main():
    manifest = json.loads((RAW / "manifest.json").read_text())
    for name, meta in manifest.items():
        actual = hashlib.sha256((RAW / name).read_bytes()).hexdigest()
        assert actual == meta["sha256"], (name, actual, meta["sha256"])

    l64, l32 = read_csv("l64_bandwidth.csv"), read_csv("l32_bandwidth.csv")
    for row in l64 + l32:
        total = int(row["cycles"])
        assert total == sum(int(row[k]) for k in
                            ("compute_cycles", "drain_cycles", "load_only_cycles", "control_cycles"))
        assert math.isclose(float(row["latency_ms"]), total / FCLK * 1e3, abs_tol=1e-9)
    dense, sparse = selected(l64, 16, "dense"), selected(l64, 16, "skip")
    l32_16, l32_8, l64_8 = selected(l32, 16, "skip"), selected(l32, 8, "skip"), selected(l64, 8, "skip")

    old = json.loads((RAW / "native_summary.json").read_text())
    plane_rows = read_csv("native_plane_cycles.csv")
    old_dense = [r for r in plane_rows if r["mode"] == "dense"]
    old_sparse = [r for r in plane_rows if r["mode"] == "skip"]
    ncmd = old["plane_commands_per_mode"]
    assert len(old_dense) == len(old_sparse) == ncmd
    overheads = {int(r["compute_cycles"]) - int(r["issued_groups"]) for r in old_dense}
    assert len(overheads) == 1
    old_overhead = overheads.pop()
    assert min(int(r["issued_groups"]) for r in old_sparse) > 0
    for mode, rows in (("dense", old_dense), ("skip", old_sparse)):
        assert sum(int(r["issued_groups"]) for r in rows) == old["totals"][mode]["issued_groups"]
        assert sum(int(r["compute_cycles"]) for r in rows) == old["totals"][mode]["compute_cycles"]
    native_issues = old["totals"]["skip"]["issued_groups"]
    native_empty_equivalent = old["totals"]["skip"]["compute_cycles"] - native_issues - ncmd * old_overhead
    new_overhead = (int(dense["compute_cycles"]) - int(dense["issues"])) // ncmd
    assert int(dense["compute_cycles"]) - int(dense["issues"]) == new_overhead * ncmd
    predicted_compute = native_issues + native_empty_equivalent + ncmd * new_overhead
    predicted_total = predicted_compute + sum(int(dense[k]) for k in
                                              ("drain_cycles", "load_only_cycles", "control_cycles"))
    native_speedup = int(dense["cycles"]) / predicted_total

    # Independent mathematical checks cover every A8 code and every legal
    # magnitude tuple for the actual 2x3 non-overlapping multiplier packing.
    for a in range(-128, 128):
        sign = int(a < 0)
        bits = a & 255
        u = []
        for g in range(4):
            b = (bits >> (2 * g)) & 3
            u.append((1 - sign) * b + sign * (3 - b + int(g == 0)))
        assert all(0 <= x <= 4 for x in u)
        assert (1 - 2 * sign) * sum(x * 4**g for g, x in enumerate(u)) == a
    combinations = 0
    for u0, u1 in itertools.product(range(5), repeat=2):
        for v0, v1, v2 in itertools.product(range(9), repeat=3):
            x = u0 + (u1 << 18)
            y = v0 + (v1 << 6) + (v2 << 12)
            assert x < 2**24 and y < 2**17
            product = x * y
            expected = [u0*v0, u0*v1, u0*v2, u1*v0, u1*v1, u1*v2]
            assert [(product >> (6*i)) & 63 for i in range(6)] == expected
            combinations += 1

    plane_stats = []
    for g in range(4):
        rows = [r for r in read_csv("phasep_issue_prediction.csv") if int(r["plane"]) == g]
        candidates = sum(int(r["dense_issues"]) for r in rows)
        issued = sum(int(r["predicted_sparse_issues"]) for r in rows)
        plane_stats.append({"plane": g, "candidates": candidates, "issued": issued,
                            "zero": candidates - issued, "skip_pct": 100*(1-issued/candidates)})
    zeros = sum(r["zero"] for r in plane_stats)
    power = {r["mode"]: r for r in read_csv("power_2tile.csv")}
    edense = float(power["dense"]["energy_mj"]) * 1000
    esparse = float(power["skip"]["energy_mj"]) * 1000
    for r in power.values():
        assert math.isclose(float(r["core_dynamic_w"])*float(r["latency_ms"]),
                            float(r["energy_mj"]), abs_tol=1e-12)

    resources = {}
    for name, filename in (("bare_l64", "current_routed_util.rpt"),
                           ("fixture_l32", "fixture_l32_util.rpt"),
                           ("fixture_l64", "fixture_l64_util.rpt")):
        resources[name] = {key: resource(filename, row)
                           for key, row in (("lut", "Slice LUTs"), ("ff", "Slice Registers"),
                                            ("occupied_slice", "Slice"), ("dsp", "DSPs"))}
    scenario = {"type": "assumed_scenario",
                "baseline": "same heterogeneous deployment with dense GEMM core",
                "vlm_ms": 30, "transfer_ms": 10, "expert_gemm_dense_ms": 80,
                "expert_rest_ms": 20, "incremental_merge_ms": 0,
                "all_mapped_gemms_assumed_speedup": native_speedup}
    baseline_ms = sum(scenario[k] for k in
                      ("vlm_ms", "transfer_ms", "expert_gemm_dense_ms", "expert_rest_ms"))
    expert_new = scenario["expert_gemm_dense_ms"]/native_speedup + scenario["expert_rest_ms"]
    plan_new = scenario["vlm_ms"] + scenario["transfer_ms"] + expert_new
    scenario.update({"dense_plan_ms": baseline_ms, "predicted_expert_ms": expert_new,
                     "predicted_plan_ms": plan_new, "dense_plan_hz": 1000/baseline_ms,
                     "predicted_plan_hz": 1000/plan_new,
                     "merge_budget_ms": baseline_ms-plan_new,
                     "qualification": "not a hardware latency prediction; all absolute inputs are scenario assumptions"})

    result = {
        "source_commit": "a0301a517b99ab7554dd82f0411bb9b2f0946da0",
        "validation": {"raw_sha256_verified": len(manifest), "bandwidth_rows_checked": len(l32)+len(l64),
                       "a8_values_checked": 256, "packing_magnitude_tuples_checked": combinations,
                       "new_rtl_experiment_run": False},
        "native_trace": {"type": "recorded_statistics", "planes": plane_stats,
                         "skip_pct": 100*old["measured_skip_fraction"],
                         "highest_plane_share_pct": 100*plane_stats[3]["zero"]/zeros,
                         "historical_rtl_core_speedup": old["streaming_core_speedup"],
                         "historical_rtl_dense_ms": old["totals"]["dense"]["end_to_end_cycles"]/FCLK*1e3,
                         "historical_rtl_skip_ms": old["totals"]["skip"]["end_to_end_cycles"]/FCLK*1e3},
        "native_current_prediction": {
            "type": "analytical_prediction", "old_fixed_cycles_per_command": old_overhead,
            "new_fixed_cycles_per_command": new_overhead, "plane_commands": ncmd,
            "native_issues": native_issues, "inferred_empty_window_equivalent_cycles": native_empty_equivalent,
            "predicted_compute_cycles": predicted_compute,
            "drain_cycles": int(dense["drain_cycles"]), "load_only_cycles_assumed": int(dense["load_only_cycles"]),
            "control_cycles": int(dense["control_cycles"]), "total_cycles": predicted_total,
            "latency_ms": predicted_total/FCLK*1e3, "speedup": native_speedup,
            "assumptions": ["same native trace and tile order", "same effective empty-window scan behavior",
                            "current nonempty-command overhead calibrated by dense RTL", "16 GB/s input service",
                            "no additional unhidden load beyond first tile", "output continuously ready",
                            "no external four-plane merge, bias, FP outliers, requantization, or writeback in timing"]},
        "bg50_rtl": {"type": "recorded_rtl", "bandwidth_gbps": 16,
                     "dense_cycles": int(dense["cycles"]), "skip_cycles": int(sparse["cycles"]),
                     "speedup": int(dense["cycles"])/int(sparse["cycles"]),
                     "dense_ms": float(dense["latency_ms"]), "skip_ms": float(sparse["latency_ms"]),
                     "effective_gops": float(sparse["throughput_gmac_s"])*2,
                     "dense_ceiling_gops": 2*2048/4*FCLK/1e9,
                     "l64_skip_latency_reduction_vs_l32_pct_at_16": 100*(1-int(sparse["cycles"])/int(l32_16["cycles"])),
                     "l64_skip_latency_reduction_vs_l32_pct_at_8": 100*(1-int(l64_8["cycles"])/int(l32_8["cycles"]))},
        "structural_arithmetic": {"type": "structural_count", "dsp_2x3": 4*85, "tail_products": 8,
                                  "dsp_2x2": 512, "dsp_reduction_pct": 100*(1-340/512),
                                  "acc16_magnitude_bound": 4*8*768,
                                  "input_bytes_560_tiles": 560*720*136,
                                  "output_acc32_bytes_with_padding": 560*4*8*256*4},
        "routed_resources": {"type": "recorded_eda", **resources},
        "two_tile_power": {"type": "saif_post_route_estimate", "dense_dynamic_w": float(power["dense"]["core_dynamic_w"]),
                           "skip_dynamic_w": float(power["skip"]["core_dynamic_w"]),
                           "dense_energy_uj": edense, "skip_energy_uj": esparse,
                           "dynamic_energy_reduction_pct": 100*(1-esparse/edense),
                           "dynamic_power_increase_pct": 100*(float(power["skip"]["core_dynamic_w"])/float(power["dense"]["core_dynamic_w"])-1),
                           "latency_reduction_pct": 100*(1-float(power["skip"]["latency_ms"])/float(power["dense"]["latency_ms"]))},
        "system_scenario": scenario,
    }
    target = PAPER/"data"/"derived_numbers.json"
    target.write_text(json.dumps(result, ensure_ascii=False, indent=2)+"\n")
    print(json.dumps({"output": str(target), "validation": result["validation"],
                      "native_prediction_speedup": native_speedup,
                      "system_scenario_plan_hz": scenario["predicted_plan_hz"]},
                     ensure_ascii=False, indent=2))

if __name__ == "__main__":
    main()
