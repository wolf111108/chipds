#!/usr/bin/env python3
"""Render six vector figures for Revision 3 (10x256, KV-INT4, RZG + 6-CR, core-only metrics)."""
import csv, json, math
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from matplotlib.patches import Rectangle, FancyArrowPatch

P = Path(__file__).resolve().parents[1]
R_OLD = Path("/home/lfwang/lrn/chipds")
R_NEW = Path("/home/lfwang/lrn/chipds_new")
E_OLD = R_OLD / "v2/docs/evidence"
E_1204 = R_NEW / "experiments/2026-12-04_pi05_captured-kv8-kv4-power-edap/evidence/pi05_captured_power_10x256_fb22ccb"
E_1205 = R_NEW / "experiments/2026-12-05_power_row-zero-gating-10x256/evidence/full_block"

OUT = P / "figures"
OUT.mkdir(exist_ok=True)

C = dict(
    blue="#3F91AB", gray="#909DA7", red="#C8787B", green="#8FB986",
    purple="#9885C0", steel="#6A91AE", teal="#69A79E", gold="#D5A460",
    ink="#303941", edge="#56636C", grid="#E2E7EB", mem="#E7E6E6",
    pale="#E8F1F5", pe="#FFF2CC", post="#FCE4D6", palegreen="#EEF6EB"
)

plt.rcParams.update({
    "font.family": "sans-serif",
    "font.sans-serif": ["Arial", "Liberation Sans", "DejaVu Sans"],
    "font.size": 7.4, "axes.labelsize": 7.4, "axes.titlesize": 7.6,
    "axes.linewidth": 0.65, "xtick.labelsize": 6.8, "ytick.labelsize": 6.8,
    "legend.fontsize": 6.8, "svg.fonttype": "none", "pdf.fonttype": 42,
    "hatch.linewidth": 0.45, "axes.edgecolor": C["edge"],
    "text.color": C["ink"], "axes.labelcolor": C["ink"],
})

def read(path):
    with path.open(newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))

def save(fig, name):
    fig.savefig(OUT / (name + ".pdf"))
    fig.savefig(OUT / (name + ".svg"))
    plt.close(fig)

def canvas(w=88, h=42):
    fig = plt.figure(figsize=(w / 25.4, h / 25.4))
    ax = fig.add_axes([0, 0, 1, 1])
    ax.set(xlim=(0, w), ylim=(0, h))
    ax.axis("off")
    return fig, ax

def box(ax, x, y, w, h, label, fc="white", fs=7.0, bold=False, lw=0.65, ls="-", ec=None):
    ax.add_patch(Rectangle((x, y), w, h, facecolor=fc, edgecolor=ec or C["edge"], lw=lw, linestyle=ls))
    if label:
        ax.text(x + w / 2, y + h / 2, label, ha="center", va="center",
                fontsize=fs, fontweight="bold" if bold else "normal")

def line(ax, pts, color=None, ls="-", lw=0.8):
    ax.plot(*zip(*pts), color=color or C["edge"], ls=ls, lw=lw, solid_capstyle="butt")

def arrow(ax, pts, color=None, ls="-"):
    if len(pts) > 2:
        line(ax, pts[:-1], color, ls)
    ax.add_patch(FancyArrowPatch(
        pts[-2], pts[-1], arrowstyle="-|>", mutation_scale=6,
        linewidth=0.8, color=color or C["edge"], linestyle=ls, shrinkA=0, shrinkB=0
    ))

def txt(ax, x, y, s, fs=7.0, ha="left", bold=False, color=None):
    ax.text(x, y, s, fontsize=fs, ha=ha, va="center",
            fontweight="bold" if bold else "normal", color=color or C["ink"])

def axis(ax, which="y"):
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.grid(axis=which, color=C["grid"], lw=0.45)
    ax.set_axisbelow(True)
    ax.tick_params(length=2.4, width=0.65, pad=2)

# ---------------------------------------------------------------------------
# Fig. 1: VLA workload & captured pi0.5 Block 9 shared BG skip ratios (P=10)
# ---------------------------------------------------------------------------
fig, ax = canvas(h=43)
txt(ax, 1, 40.5, "(a) VLA workload", bold=True)
box(ax, 1.5, 29.5, 16.5, 7, "Image / text", C["mem"], fs=6.8)
box(ax, 21.5, 29.5, 16.5, 7, "VLM\nA8W8", C["pale"], bold=True, fs=6.8)
box(ax, 21.5, 16, 16.5, 9.5, "Action expert\nA8W4 / KV4", C["pe"], bold=True, fs=6.6)
box(ax, 1.5, 16, 16.5, 8.5, "Noisy actions\nM=50", C["mem"], fs=6.6)
box(ax, 21.5, 4.5, 16.5, 6, "Action chunk", C["post"], fs=6.8)
arrow(ax, [(18, 33), (21.5, 33)])
arrow(ax, [(29.75, 29.5), (29.75, 25.5)])
arrow(ax, [(18, 20.25), (21.5, 20.25)])
arrow(ax, [(29.75, 16), (29.75, 10.5)])
arrow(ax, [(38, 20.5), (41, 20.5), (41, 12.5), (9.75, 12.5), (9.75, 16)], C["blue"], "--")
txt(ax, 1.5, 8.8, "10 denoising", fs=6.6)
txt(ax, 1.5, 5.8, "steps", fs=6.6)

txt(ax, 47.0, 40.5, "(b) Captured pi0.5 Block 9 (P=10)", bold=True)
a = fig.add_axes([0.59, 0.25, 0.39, 0.58])
op_labels = ["QK", "GUp", "QKV", "O", "Dn", "PV"]
op_skips = [37.83, 41.13, 41.23, 46.43, 65.46, 98.48]
xx = np.arange(len(op_labels))
cols = [C["steel"]] * 4 + [C["teal"], C["blue"]]
a.bar(xx, op_skips, color=cols, edgecolor=C["edge"], linewidth=0.35, width=0.64)
for i, v in enumerate(op_skips):
    a.text(i, v + 3.0, f"{v:.1f}", ha="center", fontsize=6.3)
a.set(xticks=xx, xticklabels=op_labels, ylim=(0, 116), yticks=[0, 50, 100], ylabel="Shared skip (%)")
axis(a)
txt(ax, 68.5, 2.7, "Issued row-pair zeros: 15.4-39.1%", ha="center", fs=6.1, bold=True)
save(fig, "fig1_motivation")

# ---------------------------------------------------------------------------
# Fig. 2: Exact 2x3 magnitude packing + DSP CEM/CEP gating
# ---------------------------------------------------------------------------
fig, ax = canvas(h=42)
txt(ax, 1, 39.5, "(a) Exact 2x3 packing (425 vs 640 DSP)", bold=True)
for x, w, lab, fc in [(2, 8, "u1", C["pale"]), (10, 16, "0", C["mem"]), (26, 8, "u0", C["pale"])]:
    box(ax, x, 29, w, 5, lab, fc)
txt(ax, 2, 26.8, "A offsets: 18, 0", fs=6.8)
for i, lab in enumerate(["v2", "v1", "v0"]):
    box(ax, 2 + i * 11, 18, 9, 5, lab, C["pale"])
    if i < 2:
        box(ax, 11 + i * 11, 18, 2, 5, "", C["mem"])
txt(ax, 2, 15.7, "B offsets: 12, 6, 0", fs=6.8)
box(ax, 38.5, 19, 12, 14.5, "DSP48E1\nCEM/CEP", C["pe"], bold=True, fs=6.6)
arrow(ax, [(34, 31.5), (38.5, 31.5)])
arrow(ax, [(33, 20.5), (38.5, 20.5)])
txt(ax, 44.5, 36.2, "pair_ce", ha="center", fs=6.5, bold=True, color=C["blue"])
arrow(ax, [(44.5, 35.0), (44.5, 33.5)], C["blue"])

txt(ax, 54.5, 39.5, "(b) Local lane (row_ce)", bold=True)
box(ax, 54.5, 28, 31.5, 6, "Extract six-bit field", C["pale"], fs=6.8)
box(ax, 54.5, 18, 31.5, 6, "Sign XOR [row_ce]", C["post"], fs=6.8)
box(ax, 54.5, 8, 31.5, 6, "Fabric ACC16 [row_ce]", C["pe"], bold=True, fs=6.8)
arrow(ax, [(70.25, 28), (70.25, 24)])
arrow(ax, [(70.25, 18), (70.25, 14)])
arrow(ax, [(86, 11), (87, 11), (87, 15.8), (79, 15.8), (79, 14)])
arrow(ax, [(50.5, 26), (52.5, 26), (52.5, 31), (54.5, 31)])

for i, lab in enumerate(["u1v2", "u1v1", "u1v0", "u0v2", "u0v1", "u0v0"]):
    box(ax, 2 + i * 8, 5.5, 8, 5, lab, C["pale"] if i < 3 else C["pe"], fs=6.6)
    txt(ax, 6 + i * 8, 2.5, f"{35-6*i}:{30-6*i}", fs=6.4, ha="center")
arrow(ax, [(44.5, 19), (44.5, 12.5), (26, 12.5), (26, 10.5)])
txt(ax, 70.25, 2.8, "6 lanes/DSP; 425/425 gated", ha="center", fs=6.5)
save(fig, "fig2_packing")

# ---------------------------------------------------------------------------
# Fig. 3: Proposed 10x256 GEMM core (u_dut) with RZG & 6-CR Pblock boundary
# ---------------------------------------------------------------------------
fig, ax = canvas(h=55)
box(ax, 1, 49, 86, 5, "External scheduler: load / compute / bank / plane / KV-INT4", C["mem"], bold=True, fs=6.8)
box(ax, 1, 5.5, 86, 40.5, "", fc="white", lw=0.9, ls="--", ec=C["blue"])
txt(ax, 3.0, 9.8, "u_dut (6-CR Pblock)\n88.9k LUT, 425 DSP", fs=6.0, bold=True, color=C["blue"])

box(ax, 3, 33.5, 22, 8.5, "IA BRAM\nping / pong", C["mem"], bold=True, fs=6.8)
box(ax, 3, 17.5, 22, 8.5, "Weight / KV4 BRAM\nresident tiles", C["mem"], bold=True, fs=6.1)
box(ax, 29, 32, 24, 10.5, "16-K window\nBG mask + pair/row CE", C["pale"], bold=True, fs=6.0)
box(ax, 29, 17.5, 24, 8.5, "Indexed W / KV4 read", C["pale"], fs=6.2)
arrow(ax, [(25, 37.8), (29, 37.8)], C["blue"])
arrow(ax, [(41, 32), (41, 26.0)], C["blue"])
arrow(ax, [(25, 21.7), (29, 21.7)], C["blue"])

box(ax, 57, 17.5, 17, 25.0, "", C["pe"])
txt(ax, 65.5, 40.5, "10 x 256", ha="center", bold=True, fs=7.0)
for i in range(3):
    for j in range(2):
        box(ax, 58.4 + 7.2 * j, 22.0 + 4.4 * i, 6.6, 3.6, "PE", fc="white", fs=6.6, lw=0.45)
txt(ax, 65.5, 19.3, "425 DSP / ACC16", ha="center", fs=5.8)
arrow(ax, [(53, 38.5), (57, 38.5)], C["blue"])
arrow(ax, [(53, 33.8), (57, 33.8)], C["green"], "--")
txt(ax, 55.0, 31.8, "CE", ha="center", fs=6.0, bold=True, color=C["green"])
arrow(ax, [(53, 21.7), (57, 21.7)])

box(ax, 77, 32, 8, 10.5, "ACC\nsnap.", C["post"], fs=6.7)
box(ax, 77, 17.5, 8, 9, "L64\ndrain", C["post"], fs=6.7)
arrow(ax, [(74, 37.5), (77, 37.5)])
arrow(ax, [(81, 32), (81, 26.5)])
arrow(ax, [(14, 49), (14, 42)], ls="--")
arrow(ax, [(41, 49), (41, 42.5)], ls="--")
arrow(ax, [(65.5, 49), (65.5, 42.5)], ls="--")
arrow(ax, [(81, 49), (81, 42.5)], ls="--")

box(ax, 30, 7.5, 40, 6, "Sign-extended 16-bit partial sums", C["post"], fs=6.6)
arrow(ax, [(81, 17.5), (81, 10.5), (70, 10.5)])
txt(ax, 1.5, 2.5, "Outside u_dut: radix-4 reconstruction, softmax, normalization", fs=6.8)
save(fig, "fig3_architecture")

# ---------------------------------------------------------------------------
# Fig. 4: Serial vs snapshot schedules and weight-resident traversal (P=10, M=50)
# ---------------------------------------------------------------------------
fig, ax = canvas(h=42)
txt(ax, 1, 39.5, "(a) Serial drain", bold=True)
txt(ax, 45, 39.5, "(b) ACC snapshot", bold=True)
for x in [1, 45]:
    txt(ax, x, 31, "Compute")
    txt(ax, x, 23, "Drain")
for i in range(3):
    x = 12 + i * 10
    box(ax, x, 29, 6, 4, f"C{i}", C["blue"], fs=6.8)
    box(ax, x + 6, 21, 4, 4, f"D{i}", C["red"], fs=6.8)
    x = 56 + i * 6
    box(ax, x, 29, 6, 4, f"C{i}", C["blue"], fs=6.8)
    box(ax, x + 6, 21, 4, 4, f"D{i}", C["red"], fs=6.8)
arrow(ax, [(11, 18), (43, 18)])
arrow(ax, [(55, 18), (86, 18)])

txt(ax, 1, 14.5, "(c) Weight-resident traversal (M=50, P=10 -> 5 full tiles)", bold=True)
box(ax, 2, 3, 20, 7, "W / KV4 tile\nload once", C["mem"], fs=6.8, bold=True)
line(ax, [(22, 6.5), (24.5, 6.5), (24.5, 11), (82, 11)], C["green"])
for i in range(5):
    x = 27 + i * 11.5
    box(ax, x, 2, 9.5, 6, f"M{i}\n10", C["pale"], fs=6.8)
    arrow(ax, [(x + 4.75, 11), (x + 4.75, 8)], C["green"])
save(fig, "fig4_pipeline")

# ---------------------------------------------------------------------------
# Fig. 5: Controlled sparsity sweep (8x256, 56-tile gate, archived CSVs)
# ---------------------------------------------------------------------------
g = read(E_OLD / "gate_acc_snapshot_6a37d3b/metrics.csv")
d0 = next(r for r in g if r["profile"] == "high" and r["schedule"] == "reload" and r["mode"] == "dense")
base = int(d0["cycles"])
schedules = ["reload", "resident", "snapshot_resident"]
rates, cy = [], []
for profile in ["low", "high"]:
    rows = [next(r for r in g if r["profile"] == profile and r["schedule"] == s and r["mode"] == "skip") for s in schedules]
    rates.append(float(rows[0]["bg_percent"]))
    cy.append([int(r["cycles"]) for r in rows])
mid = [92841, 93273, 84799]
doc = (E_OLD / "gate_snapshot_bg50_35238ba/README.md").read_text()
assert all(f"{n:,}" in doc for n in mid)
rates.insert(1, 50.0)
cy.insert(1, mid)
cy = np.array(cy)
assert base == 173481 and list(cy[-1]) == [69045, 29785, 21311]

fig, axs = plt.subplots(1, 2, figsize=(88 / 25.4, 43 / 25.4), gridspec_kw={"width_ratios": [1.05, 1]})
a, b = axs
axis(a)
axis(b)
s = np.linspace(0, 91, 120)
a.plot(s, 1 / (1 - s / 100), ls=":", color=C["edge"], lw=0.85)
a.axhline(1, color=C["gray"], ls="--", lw=0.9, label="B0")
for j, (col, m, name) in enumerate([(C["red"], "^", "B1"), (C["green"], "D", "B2"), (C["blue"], "o", "B3")]):
    a.plot(rates, base / cy[:, j], ls="none", marker=m, color=col, ms=4, label=name)
a.set(xlim=(0, 100), ylim=(0, 11.6), xticks=[0, 50, 100], yticks=[0, 5, 10], xlabel="BG skip (%)", ylabel="Speedup")
a.legend(ncol=2, frameon=False, loc="upper left", handletextpad=0.15, columnspacing=0.45, borderaxespad=0.1)

high = [next(r for r in g if r["profile"] == "high" and r["schedule"] == s and r["mode"] == "skip") for s in schedules]
left = np.zeros(3)
xx = np.arange(3)
for k, col, lab in [("compute_cycles", C["blue"], "Compute"),
                    ("exposed_drain_cycles", C["red"], "Drain"),
                    ("load_only_cycles", C["purple"], "Load")]:
    v = np.array([int(r[k]) / 1000 for r in high])
    b.bar(xx, v, bottom=left, width=0.65, color=col, edgecolor=C["edge"], lw=0.3, label=lab)
    left += v
for i, r in enumerate(high):
    assert int(r["compute_cycles"]) + int(r["exposed_drain_cycles"]) + int(r["load_only_cycles"]) + int(r["control_cycles"]) == int(r["cycles"])
    b.text(i, left[i] + 2, f'{int(r["cycles"])/1000:.1f}', ha="center", fontsize=6.8)
b.set(xticks=xx, xticklabels=["B1", "B2", "B3"], ylim=(0, 100), yticks=[0, 25, 50, 75], ylabel="Cycles (k)")
b.legend(frameon=False, loc="upper right", fontsize=6.8, handlelength=0.9, borderaxespad=0.1)
fig.subplots_adjust(left=0.13, right=0.98, top=0.97, bottom=0.21, wspace=0.59)
save(fig, "fig5_controlled")

# ---------------------------------------------------------------------------
# Fig. 6: Captured pi0.5 Block 9 core (u_dut) throughput & energy/EDAP ladder
# ---------------------------------------------------------------------------
ops_final = read(E_1205 / "rzg_pblock_6cr/kv_int4/power/operators_power.csv")
edap_base = read(E_1204 / "edap_summary.csv")
blk_rzg = read(E_1205 / "block_comparison.csv")

op_order = ["qk", "qkv_proj", "gate_up_proj", "o_proj", "down_proj", "pv"]
op_short = ["QK", "QKV", "GUp", "O", "Dn", "PV"]
op_gops = [float(next(r for r in ops_final if r["operator"] == o)["gops"]) for o in op_order]
assert math.isclose(op_gops[0], 360.3197, rel_tol=1e-4)
assert math.isclose(op_gops[-1], 2187.226, rel_tol=1e-4)

# Extract exact 6-stage core-only (u_dut) ablation ladder
def get_edap(kv, prof):
    r = next(x for x in edap_base if int(x["kv_bits"]) == kv and x["profile"] == prof)
    return float(r["core_energy_mj"]), float(r["core_edap_per_gmac2"])

e_d8, n_d8 = get_edap(8, "dense_l64")
e_s8, n_s8 = get_edap(8, "skip_l64")
e_f8, n_f8 = get_edap(8, "skip_l64_snapshot_reuse")
e_f4, n_f4 = get_edap(4, "skip_l64_snapshot_reuse")
r_u4 = next(x for x in blk_rzg if int(x["kv_bits"]) == 4 and x["arm"] == "rzg_unconstrained")
r_p4 = next(x for x in blk_rzg if int(x["kv_bits"]) == 4 and x["arm"] == "rzg_pblock_6cr")
e_u4, n_u4 = float(r_u4["on_core_dynamic_energy_mj"]), float(r_u4["on_core_edap_per_gmac2"])
e_p4, n_p4 = float(r_p4["on_core_dynamic_energy_mj"]), float(r_p4["on_core_edap_per_gmac2"])
assert math.isclose(e_p4, 20.657, rel_tol=1e-3)
assert math.isclose(n_p4, 9.683, rel_tol=1e-3)

stages = ["D8", "S8", "F8", "F4", "RZG", "6CR"]
energies = [e_d8, e_s8, e_f8, e_f4, e_u4, e_p4]
edaps = [n_d8, n_s8, n_f8, n_f4, n_u4, n_p4]

fig, axs = plt.subplots(1, 2, figsize=(88 / 25.4, 46 / 25.4), gridspec_kw={"width_ratios": [1.05, 1.15]})
a, b = axs
axis(a)
axis(b)

# Left: per-operator throughput (log-y, clean major ticks only)
xx_op = np.arange(len(op_order))
bar_cols = [C["steel"]] * 4 + [C["teal"], C["blue"]]
a.bar(xx_op, op_gops, width=0.60, color=bar_cols, edgecolor=C["edge"], lw=0.35)
a.axhline(256.0, color=C["gray"], ls="--", lw=0.8)
a.text(0.05, 185, "Dense peak 256", fontsize=5.8, color=C["edge"])
a.set_yscale("log")
a.set(xticks=xx_op, xticklabels=op_short, ylim=(150, 4200), ylabel="Throughput (GOPS)")
a.set_yticks([200, 500, 1000, 2000])
a.yaxis.set_major_formatter(matplotlib.ticker.ScalarFormatter())
a.yaxis.set_minor_formatter(matplotlib.ticker.NullFormatter())
a.tick_params(axis="x", labelsize=6.3)
for i, v in enumerate(op_gops):
    a.text(i, v * 1.10, f"{v:.0f}", ha="center", fontsize=5.9)
a.set_title("(a) Final KV4+RZG+6CR ops", fontsize=7.0, pad=3)

# Right: 6-stage core energy (bars) + core EDAP/GMAC^2 (line on twin axis)
xx_st = np.arange(len(stages))
st_cols = [C["gray"], C["steel"], C["teal"], C["green"], C["gold"], C["blue"]]
b.bar(xx_st, energies, width=0.58, color=st_cols, edgecolor=C["edge"], lw=0.35, label="Core E (mJ)")
b.set(xticks=xx_st, xticklabels=stages, ylim=(0, 48), yticks=[0, 15, 30, 45], ylabel="Core energy (mJ)")
b.tick_params(axis="x", labelsize=6.3)
for i, e in enumerate(energies):
    b.text(i, e + 1.2, f"{e:.1f}", ha="center", fontsize=5.8)

b2 = b.twinx()
b2.spines["top"].set_visible(False)
b2.spines["right"].set_color(C["red"])
b2.plot(xx_st, edaps, color=C["red"], marker="o", ms=3.4, lw=1.1, label="EDAP/GMAC^2")
b2.set_ylim(0, 48)
b2.set_yticks([0, 15, 30, 45])
b2.set_ylabel("Core EDAP/GMAC$^2$", color=C["red"], fontsize=6.8)
b2.tick_params(axis="y", colors=C["red"], labelsize=6.4, length=2.4, width=0.65, pad=2)
for i, dy in [(0, -4.8), (3, -4.6), (5, -4.6)]:
    b2.text(i, edaps[i] + dy, f"{edaps[i]:.1f}", ha="center", fontsize=5.8, color=C["red"], fontweight="bold")
b.set_title("(b) Core energy & EDAP ablation", fontsize=7.0, pad=3)

fig.subplots_adjust(left=0.14, right=0.88, top=0.90, bottom=0.16, wspace=0.44)
save(fig, "fig6_workload")

# Save derived JSON summary (strictly core-only u_dut numbers)
summary = {
    "scope": "Revision 3 final design: 10x256 @ 200 MHz, KV-INT4 + rzg_pblock_6cr, strictly u_dut core metrics",
    "controlled_8x256": {
        "dense_reference_cycles": base,
        "gate_rates_pct": rates,
        "gate_cycles": cy.tolist(),
        "high_common_speedup": base / int(cy[-1, -1]),
        "high_effective_gops": 2 * 50 * 720 * 2048 * 0.2 / int(cy[-1, -1]),
    },
    "pi05_block9_core_only": {
        "logical_macs": 1073561600,
        "core_lut": int(r_p4["on_core_lut"]),
        "core_dsp": int(r_p4["on_core_dsp"]),
        "core_eq_lut": int(r_p4["on_core_eq_lut"]),
        "final_latency_ms": float(r_p4["on_block_latency_ms"]),
        "final_gops": float(r_p4["on_gops"]),
        "final_core_dynamic_w": float(r_p4["on_mean_core_dynamic_w"]),
        "final_core_dynamic_energy_mj": e_p4,
        "final_core_gops_per_w": float(r_p4["on_gops"]) / float(r_p4["on_mean_core_dynamic_w"]),
        "final_core_edap_per_gmac2": n_p4,
        "ablation_stages": stages,
        "ablation_core_energy_mj": energies,
        "ablation_core_edap_per_gmac2": edaps,
        "operator_gops": dict(zip(op_order, op_gops)),
    },
}
(OUT / "derived.json").write_text(json.dumps(summary, indent=2) + "\n")
print("Generated 6 vector PDF/SVG figures and derived.json successfully.")
