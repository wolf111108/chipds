#!/usr/bin/env python3
"""Render 2-panel publication-grade V3 Fig. 7:
  (a) Controlled 17-Point Sparsity Sweep Across Bandwidths (4 / 8 / 16 GB/s, V3 10x256, 153 VCS runs)
  (b) Captured pi0.5 Block 9 Bandwidth Roofline (2-32 GB/s, V3 D1/D2/D3 incl. on-chip Softmax on QK)
      with exact AI slopes and post-route gate-level SAIF core dynamic energy annotations at 4 / 8 / 16 GB/s.
Outputs strictly to v3/figures/v3_fig7_evaluation.{png,pdf,svg} without touching v2 paper figures.
"""
import csv
from pathlib import Path
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D

REPO = Path("/home/lfwang/lrn/chipds_new")
P1_CSV = REPO / "outputs/v3_fig7/panel_a_multibw_pivot.csv"
BW_CSV = REPO / "outputs/v3_fig7/panel_b_bw_pivot.csv"
SAIF_CSV = REPO / "outputs/v3_fig7/v3_saif_block_summary.csv"
OUT_DIR = REPO / "v3/figures"
OUT_DIR.mkdir(parents=True, exist_ok=True)

TEAL  = "#1F6E8C"
CORAL = "#C85A53"
SLATE = "#4A5863"
INK   = "#1E272E"
GRID  = "#E8EEF2"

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

# ---- Load Panel (a) ----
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

# ---- Load Panel (b) Roofline ----
bw_rows = sorted(csv.DictReader(BW_CSV.open()), key=lambda r: int(r["gbps"]))
bwx = np.array([int(r["gbps"]) for r in bw_rows], dtype=float)
bwd1 = np.array([float(r["D1_gops"]) for r in bw_rows])
bwd2 = np.array([float(r["D2_gops"]) for r in bw_rows])
bwd3 = np.array([float(r["D3_gops"]) for r in bw_rows])

# ---- Load Panel (b) V3 SAIF Energy ----
saif = {}
for r in csv.DictReader(SAIF_CSV.open()):
    saif[(int(r["gbps"]), r["design"])] = r

e_d3_4  = float(saif[(4,  "D3")]["core_dynamic_energy_mj"])
e_d3_8  = float(saif[(8,  "D3")]["core_dynamic_energy_mj"])
e_d3_16 = float(saif[(16, "D3")]["core_dynamic_energy_mj"])
e_d2_4  = float(saif[(4,  "D2")]["core_dynamic_energy_mj"])
e_d2_16 = float(saif[(16, "D2")]["core_dynamic_energy_mj"])
e_d1_4  = float(saif[(4,  "D1")]["core_dynamic_energy_mj"])
e_d1_16 = float(saif[(16, "D1")]["core_dynamic_energy_mj"])

g_d3_4  = float(saif[(4,  "D3")]["gops"])
g_d2_4  = float(saif[(4,  "D2")]["gops"])
sp_4_d2 = g_d3_4 / g_d2_4
er_4_d1 = 100.0 * (e_d3_4 / e_d1_4 - 1.0)

fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(12.2, 4.7), dpi=300, gridspec_kw={"width_ratios": [1.12, 1.0]})
fig.patch.set_facecolor("#FFFFFF")

# =====================================================================
# Panel (a): Controlled 17-Point Sweep Across Bandwidths (V3 10x256)
# =====================================================================
x = by_bw[16]["x"]
ax1.set_facecolor("#FFFFFF")
ax1.grid(axis="y", color=GRID, linewidth=0.85, zorder=0)
ax1.grid(axis="x", color="#F2F5F7", linewidth=0.6, zorder=0)
ax1.spines["top"].set_visible(False)
ax1.spines["right"].set_visible(False)

ax1.fill_between(x, by_bw[4]["d3"], by_bw[16]["d3"], color=TEAL, alpha=0.10, zorder=1)
ax1.fill_between(x, by_bw[4]["d2"], by_bw[16]["d2"], color=CORAL, alpha=0.09, zorder=1)
ax1.fill_between(x, by_bw[4]["d1"], by_bw[16]["d1"], color=SLATE, alpha=0.08, zorder=1)

ls_map = {16: "-", 8: "--", 4: ":"}
lw_map = {16: 2.3, 8: 1.95, 4: 1.75}
mark_idx = [0, 2, 4, 6, 8, 10, 12, 14, 15, 16]

for bw in (16, 8, 4):
    ax1.plot(x, by_bw[bw]["d1"], color=SLATE, ls=ls_map[bw], lw=lw_map[bw] * 0.85, zorder=2)
    ax1.plot(x, by_bw[bw]["d2"], color=CORAL, ls=ls_map[bw], lw=lw_map[bw],
             marker="^", markevery=mark_idx, ms=5.0, mfc=CORAL, mec="white", mew=0.6, zorder=3)
    ax1.plot(x, by_bw[bw]["d3"], color=TEAL, ls=ls_map[bw], lw=lw_map[bw],
             marker="o", markevery=mark_idx, ms=5.2, mfc=TEAL, mec="white", mew=0.6, zorder=4)

right_labels = [
    (by_bw[16]["d3"][-1], f"D3 @ 16 GB/s: {by_bw[16]['d3'][-1]:.0f} GOPS", TEAL,  0),
    (by_bw[8]["d3"][-1],  f"D3 @ 8 GB/s: {by_bw[8]['d3'][-1]:.0f} GOPS",   TEAL,  0),
    (by_bw[16]["d2"][-1], f"D2 @ 16 GB/s: {by_bw[16]['d2'][-1]:.0f} GOPS", CORAL, +36),
    (by_bw[4]["d3"][-1],  f"D3 @ 4 GB/s: {by_bw[4]['d3'][-1]:.0f} GOPS",   TEAL,  -44),
    (by_bw[8]["d2"][-1],  f"D2 @ 8 GB/s: {by_bw[8]['d2'][-1]:.0f} GOPS",   CORAL, +16),
    (by_bw[16]["d1"][-1], f"D1 @ 8–16: {by_bw[8]['d1'][-1]:.0f}–{by_bw[16]['d1'][-1]:.0f} GOPS", SLATE, -12),
    (by_bw[4]["d2"][-1],  f"D2 @ 4 GB/s: {by_bw[4]['d2'][-1]:.0f} GOPS",   CORAL, +14),
    (by_bw[4]["d1"][-1],  f"D1 @ 4 GB/s: {by_bw[4]['d1'][-1]:.0f} GOPS",   SLATE, -56),
]
for yv, txt, col, dy in right_labels:
    ax1.text(91.5, yv + dy, txt, fontsize=7.6, fontweight="bold", color=col, va="center", ha="left")

ax1.annotate(
    "D3 @ 4 GB/s ≈ D2 @ 16 GB/s\n(4× lower external BW demand)",
    xy=(85.0, by_bw[4]["d3"][-2]), xytext=(39.0, 1140),
    ha="center", va="center", fontsize=7.8, fontweight="bold", color=INK,
    bbox=dict(boxstyle="round,pad=0.34", fc="#FFFFFF", ec=TEAL, lw=1.15),
    arrowprops=dict(arrowstyle="-|>", color=TEAL, lw=1.2, connectionstyle="arc3,rad=0.06"),
    zorder=6,
)

ax1.set_xlim(8, 130)
ax1.set_xticks(range(10, 91, 10))
ax1.set_xticklabels([f"{v}%" for v in range(10, 91, 10)], fontsize=8.8)
ax1.set_ylim(0, 2000)
ax1.set_yticks(range(0, 2001, 500))
ax1.tick_params(axis="y", labelsize=9.0)
ax1.set_xlabel("Shared BG Sparsity (%)", fontsize=10.2, fontweight="bold", labelpad=5)
ax1.set_ylabel("Effective Throughput (GOPS)", fontsize=10.2, fontweight="bold", labelpad=5)
ax1.set_title("(a) Controlled 17-Point Sweep Across Bandwidths (V3 10×256)",
              fontsize=10.4, fontweight="bold", pad=10, color=INK)

leg_a = [
    Line2D([0], [0], color=TEAL, lw=2.1, marker="o", ms=5.0, mfc=TEAL, mec="white", label="D3: +Reuse & Snap."),
    Line2D([0], [0], color=CORAL, lw=2.1, marker="^", ms=5.0, mfc=CORAL, mec="white", label="D2: +BG Skip"),
    Line2D([0], [0], color=SLATE, lw=1.8, ls="--", label="D1: Packed Dense"),
    Line2D([0], [0], color=INK, lw=1.9, ls="-", label="16 GB/s (Solid)"),
    Line2D([0], [0], color=INK, lw=1.8, ls="--", label="8 GB/s (Dashed)"),
    Line2D([0], [0], color=INK, lw=1.7, ls=":", label="4 GB/s (Dotted)"),
]
ax1.legend(handles=leg_a, loc="upper left", bbox_to_anchor=(0.01, 0.99), ncol=2,
           frameon=True, facecolor="#FFFFFF", edgecolor="#CBD5E1", framealpha=0.95,
           fontsize=7.3, columnspacing=0.9, handlelength=1.8, borderpad=0.38)

# =====================================================================
# Panel (b): Captured pi0.5 Block 9 Bandwidth Roofline (V3 + On-Chip Softmax)
# =====================================================================
ax2.set_facecolor("#FFFFFF")
ax2.grid(axis="y", color=GRID, linewidth=0.85, zorder=0)
ax2.grid(axis="x", color="#F2F5F7", linewidth=0.6, zorder=0)
ax2.spines["top"].set_visible(False)
ax2.spines["right"].set_visible(False)

bw_s_d3 = np.linspace(0, 2.95, 40)
ax2.plot(bw_s_d3, 163.77 * bw_s_d3, color=TEAL, ls=":", lw=1.35, alpha=0.70, zorder=1)
bw_s_d12 = np.linspace(0, 11.6, 40)
ax2.plot(bw_s_d12, 37.08 * bw_s_d12, color=SLATE, ls=":", lw=1.35, alpha=0.65, zorder=1)

ax2.axhline(bwd3[-1], color=TEAL, ls=":", lw=0.9, alpha=0.35, zorder=1)
ax2.axhline(bwd2[-1], color=CORAL, ls=":", lw=0.9, alpha=0.35, zorder=1)
ax2.axhline(bwd1[-1], color=SLATE, ls=":", lw=0.9, alpha=0.35, zorder=1)

ax2.axvspan(4, 8, color="#EDF6F9", alpha=0.65, zorder=0)
ax2.text(6.0, 18, "Edge FPGA\n4–8 GB/s", ha="center", va="bottom",
         fontsize=7.4, fontweight="bold", color="#2B677C", linespacing=1.12, zorder=2)

ax2.plot(bwx, bwd1, color=SLATE, lw=2.2, marker="s", ms=5.8, mfc=SLATE, mec="white", mew=0.8,
         label="D1: Packed Dense (37.1 OPs/B)", zorder=3)
ax2.plot(bwx, bwd2, color=CORAL, lw=2.3, marker="^", ms=6.5, mfc=CORAL, mec="white", mew=0.8,
         label="D2: +BG Skip (37.1 OPs/B)", zorder=4)
ax2.plot(bwx, bwd3, color=TEAL,  lw=2.6, marker="o", ms=6.6, mfc=TEAL,  mec="white", mew=0.9,
         label="D3: +Reuse, Snap. & Gate (163.8 OPs/B)", zorder=5)

ax2.text(0.55, 500, "163.8 OPs/B\n(4.4× AI)", fontsize=7.2, fontweight="bold",
         color=TEAL, ha="left", va="center", linespacing=1.12)
ax2.text(8.6, 362, "37.1 OPs/B", fontsize=7.2, fontweight="bold",
         color=SLATE, ha="center", va="center", rotation=40)

ax2.plot([4, 4], [g_d2_4, g_d3_4], color=TEAL, ls="--", lw=1.1, alpha=0.8, zorder=2)
ax2.plot([16, 16], [0, bwd2[bwx == 16][0]], color=CORAL, ls=":", lw=1.0, alpha=0.55, zorder=1)

ax2.annotate(
    "", xy=(4.2, 524), xytext=(15.8, 524),
    arrowprops=dict(arrowstyle="<->", color=TEAL, lw=1.5),
    zorder=6,
)
ax2.text(10.0, 535, "4× lower BW knee (16 → 4 GB/s)", ha="center", va="bottom",
         fontsize=7.7, fontweight="bold", color=TEAL, zorder=6)

ax2.annotate(
    f"4 GB/s: {g_d3_4:.0f} vs {g_d2_4:.0f} GOPS ({sp_4_d2:.2f}×)\n"
    f"Energy: {e_d3_4:.1f} vs {e_d1_4:.1f} mJ ({er_4_d1:+.1f}%)",
    xy=(4.2, g_d3_4 - 5.0), xytext=(13.6, 162),
    ha="left", va="center", fontsize=7.3, fontweight="bold", color=INK,
    bbox=dict(boxstyle="round,pad=0.30", fc="#FFFFFF", ec=TEAL, lw=1.1),
    arrowprops=dict(arrowstyle="-|>", color=TEAL, lw=1.1, connectionstyle="arc3,rad=-0.16"),
    zorder=7,
)

e_d3_lo, e_d3_hi = min(e_d3_4, e_d3_8, e_d3_16), max(e_d3_4, e_d3_8, e_d3_16)
d3_e_str = f"{e_d3_16:.1f} mJ" if (e_d3_hi - e_d3_lo) < 0.25 else f"{e_d3_lo:.1f}–{e_d3_hi:.1f} mJ"
ax2.text(31.6, bwd3[-1] + 15, f"{bwd3[-1]:.0f} GOPS  ({d3_e_str} @ 4–16 GB/s)",
         ha="right", va="bottom", fontsize=7.5, fontweight="bold", color=TEAL)
ax2.text(31.6, bwd2[-1] - 16, f"{bwd2[-1]:.0f} GOPS  ({e_d2_16:.1f} mJ @ 16 GB/s)",
         ha="right", va="top", fontsize=7.5, fontweight="bold", color=CORAL)
ax2.text(31.6, bwd1[-1] + 12, f"{bwd1[-1]:.0f} GOPS  ({e_d1_16:.1f} mJ @ 16 GB/s)",
         ha="right", va="bottom", fontsize=7.5, fontweight="bold", color=SLATE)

ax2.set_xlim(0, 33.2)
ax2.set_xticks([0, 4, 8, 12, 16, 24, 32])
ax2.set_xticklabels(["0", "4", "8", "12", "16", "24", "32"], fontsize=8.8)
ax2.set_ylim(0, 585)
ax2.set_yticks(range(0, 501, 100))
ax2.tick_params(axis="y", labelsize=9.0)
ax2.set_xlabel("External Input Bandwidth (GB/s)", fontsize=10.2, fontweight="bold", labelpad=5)
ax2.set_ylabel("Effective Throughput (GOPS)", fontsize=10.2, fontweight="bold", labelpad=5)
ax2.set_title(r"(b) Captured $\pi_{0.5}$ Block 9 Roofline (V3 + On-Chip Softmax)",
              fontsize=10.4, fontweight="bold", pad=10, color=INK)

ax2.legend(loc="lower right", bbox_to_anchor=(0.99, 0.02), frameon=True,
           facecolor="#FFFFFF", edgecolor="#CBD5E1", framealpha=0.95,
           fontsize=7.3, handlelength=1.8, borderpad=0.38)

plt.tight_layout(w_pad=2.0)

for ext in ("png", "pdf", "svg"):
    p = OUT_DIR / f"v3_fig7_evaluation.{ext}"
    fig.savefig(p, dpi=300, bbox_inches="tight", facecolor="#FFFFFF")
    print(f"Wrote {p}")
