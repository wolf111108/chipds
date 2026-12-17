#!/usr/bin/env python3
"""Plot standalone Fig. 3(b): 10x256 W4 Packing DSE (2,560 Products/Cycle, 200 MHz SAIF).
Saves editable vector SVG + PDF + 300-DPI PNG for direct Visio import / refinement.
Data source: experiments/2026-12-07_dse_10x256-packing-saif/evidence/comparison.csv
"""
import csv
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Patch
from matplotlib.lines import Line2D


def fmt1(v: float) -> str:
    return str(Decimal(str(v)).quantize(Decimal("0.1"), rounding=ROUND_HALF_UP))


def fmt2(v: float) -> str:
    return str(Decimal(str(v)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))


OURS_BLUE  = "#1F6E8C"
OTHER_GRAY = "#D3DCE6"
OTHER_EDGE = "#9AA8B8"
RES_RED    = "#B84A4A"
INK        = "#0F172A"

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "axes.edgecolor": "#334155",
    "axes.linewidth": 1.15,
    "xtick.color": "#1E293B",
    "ytick.color": "#1E293B",
    "text.color": INK,
    "pdf.fonttype": 42,
    "svg.fonttype": "none",
})

CSV_PATH = Path("/home/lfwang/lrn/chipds_new/experiments/2026-12-07_dse_10x256-packing-saif/evidence/comparison.csv")
rows_by_strat = {r["strategy"]: r for r in csv.DictReader(CSV_PATH.open())}

ORDER = [
    ("soft",       "Soft\n(0)",          False),
    ("p2_2_2_2_2", "2×2\n(640)",         False),
    ("p3_3_3_1",   "3×2\n(384)",         False),
    ("r2c3",       "2×3\nOurs\n(425)",   True),
    ("p4_4_2",     "4×2\n(384)",         False),
    ("p6_4",       "6×2\n(256)",         False),
    ("p8_2",       "8×2\n(256)",         False),
]

SCHEMES = []
for strat, label, ours in ORDER:
    r = rows_by_strat[strat]
    SCHEMES.append((
        label,
        float(r["eq_lut"]) / 1000.0,
        float(r["dynamic_w"]),
        ours,
        r["timing_met"] != "True",
    ))

fig, ax_l = plt.subplots(figsize=(6.4, 4.75), dpi=300)
fig.patch.set_facecolor("#FFFFFF")
ax_l.set_facecolor("#FFFFFF")
ax_r = ax_l.twinx()

x = np.arange(len(SCHEMES), dtype=float)
res_vals = [s[1] for s in SCHEMES]
pwr_vals = [s[2] for s in SCHEMES]
is_ours = [s[3] for s in SCHEMES]

ax_l.set_axisbelow(True)
ax_l.yaxis.grid(True, linestyle="-", linewidth=0.65, color="#E2E8F0", zorder=0)

ax_r.set_zorder(1)
ax_l.set_zorder(2)
ax_l.patch.set_visible(False)

bar_w = 0.56
for i, (label, res, pwr, ours, fail) in enumerate(SCHEMES):
    ax_r.bar(
        x[i],
        pwr,
        width=bar_w,
        color=OURS_BLUE if ours else OTHER_GRAY,
        edgecolor=INK if ours else OTHER_EDGE,
        linewidth=2.2 if ours else 0.9,
        zorder=3 if ours else 2,
    )
    if ours:
        ax_r.text(
            x[i], pwr + 0.07, f"{fmt2(pwr)} W",
            ha="center", va="bottom",
            fontsize=9.2, fontweight="bold", color=INK, zorder=6,
        )
    elif fail:
        ax_r.text(
            x[i] - 0.14, pwr + 0.07, f"{fmt2(pwr)} W\n(Timing Fail)",
            ha="center", va="bottom",
            fontsize=8.0, fontweight="bold", color="#7F1D1D", linespacing=1.08, zorder=6,
        )
    elif i == 5:
        ax_r.text(
            x[i], pwr - 0.14, fmt2(pwr),
            ha="center", va="top",
            fontsize=8.6, fontweight="normal", color="#334155", zorder=6,
        )
    else:
        ax_r.text(
            x[i], pwr + 0.07, fmt2(pwr),
            ha="center", va="bottom",
            fontsize=8.6, fontweight="normal", color="#475569", zorder=6,
        )

ax_l.plot(
    x, res_vals,
    color=RES_RED,
    linewidth=2.3,
    marker="o",
    markersize=6.6,
    markerfacecolor=RES_RED,
    markeredgecolor="#FFFFFF",
    markeredgewidth=0.95,
    zorder=5,
)

res_y_offsets = [-3.6, 2.8, 2.5, 3.0, 2.8, 3.2, -5.2]
res_x_offsets = [0.0, 0.0, 0.16, 0.04, -0.04, -0.14, 0.02]
for i, val in enumerate(res_vals):
    ax_l.text(
        x[i] + res_x_offsets[i],
        val + res_y_offsets[i],
        fmt1(val),
        ha="center",
        va="bottom" if res_y_offsets[i] > 0 else "top",
        fontsize=8.6,
        fontweight="bold" if is_ours[i] else "normal",
        color=RES_RED,
        zorder=6,
    )

ax_r.annotate(
    "−35.2% Power\nPareto Optimal",
    xy=(3.0, 1.72),
    xytext=(2.58, 2.20),
    ha="center", va="center",
    fontsize=8.3, fontweight="bold", color=OURS_BLUE,
    bbox=dict(boxstyle="round,pad=0.32", facecolor="#F0F8FB", edgecolor=OURS_BLUE, linewidth=1.05),
    arrowprops=dict(arrowstyle="-|>", color=OURS_BLUE, lw=1.1, connectionstyle="arc3,rad=-0.12"),
    zorder=7,
)

ax_l.set_xlim(-0.62, len(SCHEMES) - 0.38)
ax_l.set_ylim(0, 88)
ax_l.set_yticks(range(0, 81, 10))
ax_l.set_ylabel("Resource (kEq.LUT)", fontsize=10.8, fontweight="bold", color=RES_RED, labelpad=6)
ax_l.tick_params(axis="y", colors=RES_RED, labelsize=9.5)

ax_r.set_ylim(0, 4.15)
ax_r.set_yticks([0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0])
ax_r.set_yticklabels(["0", "0.5", "1.0", "1.5", "2.0", "2.5", "3.0", "3.5", "4.0"])
ax_r.set_ylabel("SAIF Dynamic Power (W)", fontsize=10.8, fontweight="bold", color=OURS_BLUE, labelpad=6)
ax_r.tick_params(axis="y", colors=OURS_BLUE, labelsize=9.5)

ax_l.set_xticks(x)
ax_l.set_xticklabels([s[0] for s in SCHEMES], fontsize=9.2)
for tick, ours in zip(ax_l.get_xticklabels(), is_ours):
    if ours:
        tick.set_fontweight("bold")
        tick.set_color(INK)
ax_l.tick_params(axis="x", length=0, pad=6)

ax_l.spines["top"].set_visible(False)
ax_l.spines["right"].set_visible(False)
ax_l.spines["left"].set_color(RES_RED)
ax_l.spines["left"].set_linewidth(1.25)
ax_r.spines["top"].set_visible(False)
ax_r.spines["left"].set_visible(False)
ax_r.spines["right"].set_color(OURS_BLUE)
ax_r.spines["right"].set_linewidth(1.25)

ax_l.set_title(
    "(b) 10×256 W4 Packing DSE (2,560 Products/Cycle, 200 MHz SAIF)",
    fontsize=10.8, fontweight="bold", color=INK, pad=10,
)

handles = [
    Patch(facecolor=OURS_BLUE, edgecolor=INK, linewidth=1.6, label="Dynamic Power (Ours)"),
    Patch(facecolor=OTHER_GRAY, edgecolor=OTHER_EDGE, linewidth=0.8, label="Dynamic Power (Others)"),
    Line2D([0], [0], color=RES_RED, lw=2.1, marker="o", markersize=5.8,
           markerfacecolor=RES_RED, markeredgecolor="#FFFFFF", label="Resource (kEq.LUT)"),
]
ax_l.legend(
    handles=handles,
    loc="upper left",
    bbox_to_anchor=(0.01, 0.99),
    frameon=True,
    facecolor="#FFFFFF",
    edgecolor="#CBD5E1",
    framealpha=0.95,
    fontsize=8.2,
    handlelength=1.4,
    labelspacing=0.35,
    borderpad=0.45,
)

plt.tight_layout()

out_dir = Path("/home/lfwang/lrn/chipds_new/paper/v4_en/figures")
out_dir.mkdir(parents=True, exist_ok=True)
for ext in ("png", "pdf", "svg"):
    out_path = out_dir / f"fig3b_packing_dse.{ext}"
    fig.savefig(out_path, dpi=300, bbox_inches="tight", facecolor="#FFFFFF")
    print(f"Wrote {out_path}")
