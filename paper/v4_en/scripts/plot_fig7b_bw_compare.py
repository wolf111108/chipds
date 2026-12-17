#!/usr/bin/env python3
"""Generate standalone Fig. 7(b)-style comparison plots at 4 GB/s and 8 GB/s on captured pi0.5 Block 9
using EXACT post-route 200-MHz gate-level SAIF core dynamic power & energy (u_dut, 97% net match).
Left axis (bars):  Effective Throughput (GOPS)
Right axis (line): Core Dynamic Energy (mJ), annotated with exact (Core Power W × Latency ms)
Data source: experiments/2026-12-09_pi05_bw4-bw8-saif-power-10x256/evidence/bw_power_summary.csv
"""
import csv
from pathlib import Path
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Patch
from matplotlib.lines import Line2D

CSV_PATH = Path("/home/lfwang/lrn/chipds_new/experiments/2026-12-09_pi05_bw4-bw8-saif-power-10x256/evidence/bw_power_summary.csv")
OUT_DIR = Path("/home/lfwang/lrn/chipds_new/paper/v4_en/figures")

BAR_COLORS = ["#8C96A0", "#DF968B", "#6BA5BC"]   # D1 slate, D2 coral, D3 Fig.7 blue
BAR_EDGES  = ["#3E4A56", "#8F3F36", "#1F6E8C"]
AMBER      = "#C68425"
INK        = "#1E272E"

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "axes.edgecolor": "#334155",
    "axes.linewidth": 1.1,
    "xtick.color": INK,
    "ytick.color": INK,
    "text.color": INK,
    "pdf.fonttype": 42,
    "svg.fonttype": "none",
})

by_bw = {}
for r in csv.DictReader(CSV_PATH.open()):
    by_bw.setdefault(int(r["input_gbps"]), {})[r["design"]] = r


def make_plot(gbps: int) -> None:
    ds = [by_bw[gbps]["D1"], by_bw[gbps]["D2"], by_bw[gbps]["D3"]]
    gops = [float(r["gops"]) for r in ds]
    lat  = [float(r["block_latency_ms"]) for r in ds]
    pwr  = [float(r["mean_core_dynamic_w"]) for r in ds]
    eng  = [float(r["core_dynamic_energy_mj"]) for r in ds]

    d2_sp = gops[1] / gops[0]
    d3_sp = gops[2] / gops[0]
    d3_vs_d2 = gops[2] / gops[1]
    e_red_d2 = (1.0 - eng[1] / eng[0]) * 100.0
    e_red_d3 = (1.0 - eng[2] / eng[0]) * 100.0

    fig, ax_l = plt.subplots(figsize=(5.5, 4.75), dpi=300)
    fig.patch.set_facecolor("#FFFFFF")
    ax_l.set_facecolor("#FFFFFF")
    ax_r = ax_l.twinx()

    x = np.arange(3, dtype=float)
    bar_w = 0.56

    ax_l.set_axisbelow(True)
    ax_l.yaxis.grid(True, linestyle="-", linewidth=0.7, color="#E6ECF0", zorder=0)

    # Throughput bars
    for i in range(3):
        ax_l.bar(
            x[i], gops[i], width=bar_w,
            color=BAR_COLORS[i], edgecolor=BAR_EDGES[i],
            linewidth=1.5 if i == 2 else 1.2, zorder=2,
        )
        ax_l.text(
            x[i], gops[i] + 12, f"{gops[i]:.1f}",
            ha="center", va="bottom", fontsize=10.2, fontweight="bold", color=INK, zorder=5,
        )

    # Speedup annotations inside bars
    ax_l.text(
        2.0, gops[2] * 0.78,
        f"{d3_sp:.2f}× vs D1\n{d3_vs_d2:.2f}× vs D2",
        ha="center", va="center", fontsize=8.1, fontweight="bold", color="#FFFFFF",
        linespacing=1.22, zorder=5,
    )
    if gbps == 4:
        ax_l.text(
            1.0, gops[1] * 0.50,
            f"{d2_sp:.2f}× vs D1\n(BW-walled)",
            ha="center", va="center", fontsize=7.6, fontweight="bold", color="#5C2019",
            linespacing=1.18, zorder=5,
        )
    else:
        ax_l.text(
            1.0, gops[1] * 0.30,
            f"{d2_sp:.2f}× vs D1",
            ha="center", va="center", fontsize=8.0, fontweight="bold", color="#5C2019", zorder=5,
        )

    # Core Dynamic Energy line on right axis
    ax_r.plot(
        x, eng, color=AMBER, linewidth=2.6, marker="o", markersize=8.5,
        markerfacecolor=AMBER, markeredgecolor="#FFFFFF", markeredgewidth=1.4, zorder=6,
    )

    # Badges matching Fig. 7(b): Energy (mJ) + reduction % + (Power W × Latency ms)
    badges = [
        f"{eng[0]:.2f} mJ\n({pwr[0]:.2f} W × {lat[0]:.2f} ms)",
        f"{eng[1]:.2f} mJ ({-e_red_d2:+.1f}%)\n{pwr[1]:.2f} W × {lat[1]:.2f} ms",
        f"{eng[2]:.2f} mJ ({-e_red_d3:+.1f}%)\n{pwr[2]:.2f} W × {lat[2]:.2f} ms",
    ]
    if gbps == 4:
        offsets = [(0.0, 4.1), (0.0, 4.1), (0.0, -4.6)]
    else:
        offsets = [(0.0, 4.1), (0.0, -4.7), (0.0, -4.6)]

    for i in range(3):
        dx, dy = offsets[i]
        ax_r.text(
            x[i] + dx, eng[i] + dy, badges[i],
            ha="center", va="center", fontsize=7.5, fontweight="bold", color="#FFFFFF",
            bbox=dict(boxstyle="round,pad=0.30", fc="#C9923E", ec="none", alpha=0.95),
            linespacing=1.16, zorder=7,
        )

    ax_l.set_xlim(-0.58, 2.58)
    ax_l.set_ylim(0, 560)
    ax_l.set_yticks(range(0, 501, 100))
    ax_l.set_ylabel("Effective Throughput (GOPS)", fontsize=10.5, fontweight="bold", labelpad=6)

    ax_r.set_ylim(0, 46.0)
    ax_r.set_yticks(range(0, 41, 10))
    ax_r.set_ylabel("Core Dynamic Energy (mJ)", fontsize=10.5, fontweight="bold", color=AMBER, labelpad=6)
    ax_r.tick_params(axis="y", colors=AMBER, labelsize=9.5)

    ax_l.set_xticks(x)
    ax_l.set_xticklabels([
        "1. Packed\nDense (D1)",
        "2. + BG\nSkip (D2)",
        "3. +Weight Reuse,\nOverlap & Gate (D3)",
    ], fontsize=8.8, fontweight="bold")
    ax_l.tick_params(axis="x", length=0, pad=6)

    ax_l.spines["top"].set_visible(False)
    ax_r.spines["top"].set_visible(False)
    ax_l.spines["right"].set_visible(False)
    ax_r.spines["left"].set_visible(False)
    ax_r.spines["right"].set_color(AMBER)
    ax_r.spines["right"].set_linewidth(1.2)

    ax_l.set_title(
        rf"(b) Throughput & Energy in $\pi_{{0.5}}$ ({gbps} GB/s)",
        fontsize=11.0, fontweight="bold", pad=28, color=INK,
    )

    handles = [
        Patch(facecolor="#5B6773", edgecolor="#3E4A56", label="Throughput (D1/D2/D3)"),
        Line2D([0], [0], color=AMBER, lw=2.3, marker="o", markersize=6.5,
               markerfacecolor=AMBER, markeredgecolor="#FFFFFF", label="Core Dynamic Energy (mJ)"),
    ]
    ax_l.legend(
        handles=handles, loc="upper center", bbox_to_anchor=(0.5, 1.09),
        ncol=2, frameon=True, facecolor="#FFFFFF", edgecolor="#CBD5E1",
        fontsize=8.2, columnspacing=1.1, handlelength=1.5,
    )

    plt.tight_layout()
    for ext in ("png", "pdf", "svg"):
        p = OUT_DIR / f"fig7b_{gbps}gbps.{ext}"
        fig.savefig(p, dpi=300, bbox_inches="tight", facecolor="#FFFFFF")
        print(f"Wrote {p}")
    plt.close(fig)


for bw in (4, 8):
    make_plot(bw)
