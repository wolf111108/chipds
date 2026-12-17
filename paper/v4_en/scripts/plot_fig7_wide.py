#!/usr/bin/env python3
"""Render double-column (figure*) 4-panel Fig. 7:
  (a) Controlled 17-point sparsity sweep across 4 / 8 / 16 GB/s (10x256, 153 VCS runs)
  (b) Captured pi0.5 Block 9 @ 4 GB/s  (Throughput bars + post-route SAIF Core Dynamic Energy line)
  (c) Captured pi0.5 Block 9 @ 8 GB/s  (Throughput bars + post-route SAIF Core Dynamic Energy line)
  (d) Captured pi0.5 Block 9 @ 16 GB/s (Throughput bars + post-route SAIF Core Dynamic Energy line)
"""
import csv
from pathlib import Path
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.gridspec import GridSpec
from matplotlib.lines import Line2D
from matplotlib.patches import Patch

REPO = Path("/home/lfwang/lrn/chipds_new")
P1_CSV = REPO / "experiments/2026-12-07_pi05_17pt-sparsity-sweep-10x256/evidence/multibw_pivot.csv"
BW48_CSV = REPO / "experiments/2026-12-09_pi05_bw4-bw8-saif-power-10x256/evidence/bw_power_summary.csv"
EDAP16_CSV = REPO / "experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb/edap_summary.csv"
RZG16_CSV = REPO / "experiments/2026-12-05_power_row-zero-gating-10x256/evidence/full_block/block_comparison.csv"
OUT_DIR = REPO / "paper/v4_en/figures"

TEAL   = "#1F6E8C"
CORAL  = "#C85A53"
SLATE  = "#4A5863"
AMBER  = "#C68425"
INK    = "#1E272E"
GRID   = "#E6ECF0"

BAR_COLORS = ["#8C96A0", "#DF968B", "#6BA5BC"]   # D1 slate, D2 coral, D3 Fig.7 blue
BAR_EDGES  = ["#3E4A56", "#8F3F36", "#1F6E8C"]

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "axes.edgecolor": "#34414B",
    "axes.linewidth": 1.05,
    "text.color": INK,
    "axes.labelcolor": INK,
    "xtick.color": INK,
    "ytick.color": INK,
    "pdf.fonttype": 42,
    "svg.fonttype": "none",
})

# ---- Load Panel (a) 17-point multi-BW data ----
p1_rows = list(csv.DictReader(P1_CSV.open()))
by_bw = {}
for bw in (4, 8, 16):
    rs = sorted((r for r in p1_rows if int(r["gbps"]) == bw), key=lambda r: int(r["bg_pct"]))
    by_bw[bw] = dict(
        x=np.array([int(r["bg_pct"]) for r in rs]),
        d1=np.array([float(r["D1_dense_gops"]) for r in rs]),
        d2=np.array([float(r["D2_skip_gops"]) for r in rs]),
        d3=np.array([float(r["D3_full_gops"]) for r in rs]),
    )

# ---- Load Panels (b), (c), (d) pi0.5 Block 9 data (4, 8, 16 GB/s) ----
bw_data = {}
for r in csv.DictReader(BW48_CSV.open()):
    bw_data.setdefault(int(r["input_gbps"]), {})[r["design"]] = dict(
        gops=float(r["gops"]),
        lat=float(r["block_latency_ms"]),
        pwr=float(r["mean_core_dynamic_w"]),
        eng=float(r["core_dynamic_energy_mj"]),
    )

edap_rows = list(csv.DictReader(EDAP16_CSV.open()))
rzg_rows = list(csv.DictReader(RZG16_CSV.open()))
r16_d1 = next(r for r in edap_rows if int(r["kv_bits"]) == 4 and r["profile"] == "dense_l64")
r16_d2 = next(r for r in edap_rows if int(r["kv_bits"]) == 4 and r["profile"] == "skip_l64")
r16_d3 = next(r for r in rzg_rows if int(r["kv_bits"]) == 4 and r["arm"] == "rzg_pblock_6cr")

bw_data[16] = {
    "D1": dict(
        gops=2 * int(r16_d1["block_macs"]) / (float(r16_d1["latency_ms"]) * 1e6),
        lat=float(r16_d1["latency_ms"]),
        pwr=float(r16_d1["core_energy_mj"]) / float(r16_d1["latency_ms"]),
        eng=float(r16_d1["core_energy_mj"]),
    ),
    "D2": dict(
        gops=2 * int(r16_d2["block_macs"]) / (float(r16_d2["latency_ms"]) * 1e6),
        lat=float(r16_d2["latency_ms"]),
        pwr=float(r16_d2["core_energy_mj"]) / float(r16_d2["latency_ms"]),
        eng=float(r16_d2["core_energy_mj"]),
    ),
    "D3": dict(
        gops=float(r16_d3["on_gops"]),
        lat=float(r16_d3["on_block_latency_ms"]),
        pwr=float(r16_d3["on_mean_core_dynamic_w"]),
        eng=float(r16_d3["on_core_dynamic_energy_mj"]),
    ),
}

# ---- Build wide double-column 4-panel figure ----
fig = plt.figure(figsize=(15.4, 4.45), dpi=300)
fig.patch.set_facecolor("#FFFFFF")

# Left Panel (a) occupies [0.042..0.375], Right Panels (b)(c)(d) occupy [0.435..0.952]
ax_a = fig.add_axes([0.045, 0.14, 0.315, 0.72])
ax_b = fig.add_axes([0.435, 0.14, 0.158, 0.72])
ax_c = fig.add_axes([0.613, 0.14, 0.158, 0.72])
ax_d = fig.add_axes([0.791, 0.14, 0.158, 0.72])

# =====================================================================
# Panel (a): Controlled 17-Point Sweep Across Bandwidths (10x256)
# =====================================================================
x = by_bw[16]["x"]
ax_a.set_facecolor("#FFFFFF")
ax_a.grid(axis="y", color=GRID, linewidth=0.8, zorder=0)
ax_a.grid(axis="x", color="#F2F5F7", linewidth=0.6, zorder=0)
ax_a.spines["top"].set_visible(False)
ax_a.spines["right"].set_visible(False)

# Subtle color-matched bandwidth bands
ax_a.fill_between(x, by_bw[4]["d3"], by_bw[16]["d3"], color=TEAL, alpha=0.10, zorder=1)
ax_a.fill_between(x, by_bw[4]["d2"], by_bw[16]["d2"], color=CORAL, alpha=0.09, zorder=1)
ax_a.fill_between(x, by_bw[4]["d1"], by_bw[16]["d1"], color=SLATE, alpha=0.08, zorder=1)

# Plot D1 / D2 / D3 across 4, 8, 16 GB/s
ls_map = {16: "-", 8: "--", 4: ":"}
lw_map = {16: 2.2, 8: 1.9, 4: 1.7}
mark_idx = [0, 2, 4, 6, 8, 10, 12, 14, 15, 16]

for bw in (16, 8, 4):
    ax_a.plot(x, by_bw[bw]["d1"], color=SLATE, ls=ls_map[bw], lw=lw_map[bw] * 0.85, zorder=2)
    ax_a.plot(x, by_bw[bw]["d2"], color=CORAL, ls=ls_map[bw], lw=lw_map[bw],
              marker="^", markevery=mark_idx, ms=4.8, mfc=CORAL, mec="white", mew=0.6, zorder=3)
    ax_a.plot(x, by_bw[bw]["d3"], color=TEAL, ls=ls_map[bw], lw=lw_map[bw],
              marker="o", markevery=mark_idx, ms=5.0, mfc=TEAL, mec="white", mew=0.6, zorder=4)

# Right-edge direct labels with units
right_labels = [
    (by_bw[16]["d3"][-1], "D3 @ 16 GB/s: 1835 GOPS", TEAL,  0),
    (by_bw[8]["d3"][-1],  "D3 @ 8 GB/s: 1100 GOPS",  TEAL,  0),
    (by_bw[16]["d2"][-1], "D2 @ 16 GB/s: 587 GOPS",  CORAL, +36),
    (by_bw[4]["d3"][-1],  "D3 @ 4 GB/s: 570 GOPS",   TEAL,  -44),
    (by_bw[8]["d2"][-1],  "D2 @ 8 GB/s: 295 GOPS",   CORAL, +16),
    (by_bw[16]["d1"][-1], "D1 @ 8–16: 232–235 GOPS", SLATE, -12),
    (by_bw[4]["d2"][-1],  "D2 @ 4 GB/s: 148 GOPS",   CORAL, +14),
    (by_bw[4]["d1"][-1],  "D1 @ 4 GB/s: 146 GOPS",   SLATE, -56),
]
for yv, txt, col, dy in right_labels:
    ax_a.text(91.5, yv + dy, txt, fontsize=7.2, fontweight="bold", color=col, va="center", ha="left")

# Callout: D3 @ 4 GB/s ≈ D2 @ 16 GB/s
ax_a.annotate(
    "D3 @ 4 GB/s ≈ D2 @ 16 GB/s\n(4× lower external BW demand)",
    xy=(85.0, 572), xytext=(39.0, 1140),
    ha="center", va="center", fontsize=7.5, fontweight="bold", color=INK,
    bbox=dict(boxstyle="round,pad=0.32", fc="#FFFFFF", ec=TEAL, lw=1.1),
    arrowprops=dict(arrowstyle="-|>", color=TEAL, lw=1.15, connectionstyle="arc3,rad=0.06"),
    zorder=6,
)

ax_a.set_xlim(8, 128)
ax_a.set_xticks(range(10, 91, 10))
ax_a.set_xticklabels([f"{v}%" for v in range(10, 91, 10)], fontsize=8.4)
ax_a.set_ylim(0, 2000)
ax_a.set_yticks(range(0, 2001, 500))
ax_a.tick_params(axis="y", labelsize=8.6)
ax_a.set_xlabel("Shared BG Sparsity (%)", fontsize=9.6, fontweight="bold", labelpad=5)
ax_a.set_ylabel("Effective Throughput (GOPS)", fontsize=9.8, fontweight="bold", labelpad=5)
ax_a.set_title("(a) Controlled 17-Point Sweep Across Bandwidths (10×256)",
               fontsize=10.2, fontweight="bold", pad=12, color=INK)

leg_a = [
    Line2D([0], [0], color=TEAL, lw=2.0, marker="o", ms=4.8, mfc=TEAL, mec="white", label="D3: +Reuse & Snap."),
    Line2D([0], [0], color=CORAL, lw=2.0, marker="^", ms=4.8, mfc=CORAL, mec="white", label="D2: +BG Skip"),
    Line2D([0], [0], color=SLATE, lw=1.8, ls="--", label="D1: Packed Dense"),
    Line2D([0], [0], color=INK, lw=1.8, ls="-", label="16 GB/s (Solid)"),
    Line2D([0], [0], color=INK, lw=1.7, ls="--", label="8 GB/s (Dashed)"),
    Line2D([0], [0], color=INK, lw=1.6, ls=":", label="4 GB/s (Dotted)"),
]
ax_a.legend(handles=leg_a, loc="upper left", bbox_to_anchor=(0.01, 0.99), ncol=2,
            frameon=True, facecolor="#FFFFFF", edgecolor="#CBD5E1", framealpha=0.95,
            fontsize=6.9, columnspacing=0.9, handlelength=1.8, borderpad=0.35)

# =====================================================================
# Panels (b), (c), (d): Captured pi0.5 Block 9 @ 4, 8, 16 GB/s
# Shared left Y (0..560 GOPS) and right Y (0..45 mJ) for instant visual comparison!
# =====================================================================
panel_specs = [
    (ax_b, 4,  r"(b) $\pi_{0.5}$ @ 4 GB/s",  True,  False),
    (ax_c, 8,  r"(c) $\pi_{0.5}$ @ 8 GB/s",  False, False),
    (ax_d, 16, r"(d) $\pi_{0.5}$ @ 16 GB/s", False, True),
]

x_bars = np.arange(3, dtype=float)
bar_w = 0.64

for ax_l, gbps, title, show_left_y, show_right_y in panel_specs:
    ax_l.set_facecolor("#FFFFFF")
    ax_r = ax_l.twinx()

    ds = [bw_data[gbps]["D1"], bw_data[gbps]["D2"], bw_data[gbps]["D3"]]
    gops = [d["gops"] for d in ds]
    lat  = [d["lat"]  for d in ds]
    pwr  = [d["pwr"]  for d in ds]
    eng  = [d["eng"]  for d in ds]

    d2_sp = gops[1] / gops[0]
    d3_sp = gops[2] / gops[0]
    d3_vs_d2 = gops[2] / gops[1]
    e_red_d2 = (1.0 - eng[1] / eng[0]) * 100.0
    e_red_d3 = (1.0 - eng[2] / eng[0]) * 100.0

    ax_l.set_axisbelow(True)
    ax_l.yaxis.grid(True, linestyle="-", linewidth=0.7, color=GRID, zorder=0)

    # Throughput bars
    for i in range(3):
        ax_l.bar(
            x_bars[i], gops[i], width=bar_w,
            color=BAR_COLORS[i], edgecolor=BAR_EDGES[i],
            linewidth=1.5 if i == 2 else 1.15, zorder=2,
        )
        # In 8 GB/s Panel (c), amber dot for D2 sits right at y~308 GOPS; lift 294.1 cleanly above it
        y_top_off = 32 if (gbps == 8 and i == 1) else 11
        ax_l.text(
            x_bars[i], gops[i] + y_top_off, f"{gops[i]:.1f}",
            ha="center", va="bottom", fontsize=8.8, fontweight="bold", color=INK, zorder=5,
        )

    # Speedup callout cleanly inside D3 bar
    d3_txt = f"{d3_sp:.2f}× D1\n{d3_vs_d2:.2f}× D2" if gbps < 16 else "2.08× D1\n100.7% id."
    ax_l.text(
        2.0, gops[2] * 0.78, d3_txt,
        ha="center", va="center", fontsize=6.4, fontweight="bold", color="#FFFFFF",
        linespacing=1.20, zorder=5,
    )
    if gbps == 4:
        ax_l.text(
            1.0, gops[1] * 0.48, "1.00×\n(BW wall)",
            ha="center", va="center", fontsize=6.3, fontweight="bold", color="#5C2019",
            linespacing=1.15, zorder=5,
        )
    elif gbps == 8:
        ax_l.text(
            1.0, gops[1] * 0.25, f"{d2_sp:.2f}× D1",
            ha="center", va="center", fontsize=6.5, fontweight="bold", color="#5C2019", zorder=5,
        )

    # Core Dynamic Energy line
    ax_r.plot(
        x_bars, eng, color=AMBER, linewidth=2.3, marker="o", markersize=7.2,
        markerfacecolor=AMBER, markeredgecolor="#FFFFFF", markeredgewidth=1.2, zorder=6,
    )

    badges = [
        f"{eng[0]:.2f} mJ\n{pwr[0]:.2f}W×{lat[0]:.2f}ms",
        f"{eng[1]:.2f} mJ (-{e_red_d2:.1f}%)\n{pwr[1]:.2f}W×{lat[1]:.2f}ms",
        f"{eng[2]:.2f} mJ (-{e_red_d3:.1f}%)\n{pwr[2]:.2f}W×{lat[2]:.2f}ms",
    ]
    if gbps == 4:
        offsets = [(0.05, 4.3), (0.0, 4.3), (-0.06, -5.0)]
    elif gbps == 8:
        offsets = [(0.05, 4.3), (-0.08, -4.7), (0.06, -5.2)]
    else:
        offsets = [(0.05, 4.3), (-0.08, -4.7), (0.06, -5.2)]

    for i in range(3):
        dx, dy = offsets[i]
        ax_r.text(
            x_bars[i] + dx, eng[i] + dy, badges[i],
            ha="center", va="center", fontsize=6.15, fontweight="bold", color="#FFFFFF",
            bbox=dict(boxstyle="round,pad=0.24", fc="#C9923E", ec="none", alpha=0.95),
            linespacing=1.15, zorder=7,
        )

    ax_l.set_xlim(-0.56, 2.56)
    ax_l.set_ylim(0, 560)
    ax_l.set_yticks(range(0, 501, 100))
    ax_r.set_ylim(0, 45.5)
    ax_r.set_yticks(range(0, 41, 10))

    if show_left_y:
        ax_l.set_ylabel("Effective Throughput (GOPS)", fontsize=9.6, fontweight="bold", labelpad=4)
        ax_l.tick_params(axis="y", labelsize=8.6)
    else:
        ax_l.tick_params(axis="y", left=False, labelleft=False)
        ax_l.spines["left"].set_color("#CBD5E1")
        ax_l.spines["left"].set_linestyle("--")
        ax_l.spines["left"].set_linewidth(0.8)

    if show_right_y:
        ax_r.set_ylabel("Core Dynamic Energy (mJ)", fontsize=9.6, fontweight="bold", color=AMBER, labelpad=5)
        ax_r.tick_params(axis="y", colors=AMBER, labelsize=8.6)
        ax_r.spines["right"].set_color(AMBER)
        ax_r.spines["right"].set_linewidth(1.2)
    else:
        ax_r.tick_params(axis="y", right=False, labelright=False)
        ax_r.spines["right"].set_visible(False)

    ax_l.set_xticks(x_bars)
    ax_l.set_xticklabels(["D1\nDense", "D2\n+Skip", "D3\n+Full"], fontsize=8.4, fontweight="bold")
    ax_l.tick_params(axis="x", length=0, pad=5)

    ax_l.spines["top"].set_visible(False)
    ax_r.spines["top"].set_visible(False)
    ax_l.spines["right"].set_visible(False)
    ax_r.spines["left"].set_visible(False)

    ax_l.set_title(title, fontsize=10.0, fontweight="bold", pad=12, color=INK)

# Shared legend centered above Panels (b)-(d)
leg_bcd = [
    Patch(facecolor=BAR_COLORS[0], edgecolor=BAR_EDGES[0], label="D1: Packed Dense"),
    Patch(facecolor=BAR_COLORS[1], edgecolor=BAR_EDGES[1], label="D2: +BG Skip"),
    Patch(facecolor=BAR_COLORS[2], edgecolor=BAR_EDGES[2], label="D3: +Reuse, Snap. & Gate"),
    Line2D([0], [0], color=AMBER, lw=2.2, marker="o", ms=6.0,
           markerfacecolor=AMBER, markeredgecolor="#FFFFFF", label="Core Dynamic Energy (mJ)"),
]
fig.legend(
    handles=leg_bcd,
    loc="upper center",
    bbox_to_anchor=(0.692, 0.995),
    ncol=4,
    frameon=True,
    facecolor="#FFFFFF",
    edgecolor="#CBD5E1",
    framealpha=0.96,
    fontsize=7.9,
    columnspacing=1.1,
    handlelength=1.4,
    borderpad=0.35,
)

for ext in ("png", "pdf", "svg"):
    p = OUT_DIR / f"fig7_evaluation.{ext}"
    fig.savefig(p, dpi=300, bbox_inches="tight", facecolor="#FFFFFF")
    print(f"Wrote {p}")
