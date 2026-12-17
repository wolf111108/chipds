# Revision 4 (`v4_en`) — IEEE TCAS-II Manuscript

Architecture & Narrative: **DSP-Packed Bit-Group Sparse GEMM Accelerator with Pipelined Dataflow for Edge VLA Models** (`10×256` @ 200 MHz on VC709, fixed `A8W4 / KV-INT4` baseline, strictly `u_dut` core-only metrics, unified Nano Banana figures).

## Directory Contents

- `main.tex`, `references.tex`, `sections/00_abstract.tex` .. `05_conclusion.tex` — 5-section IEEE TCAS-II manuscript following the updated storyline:
  1. **Introduction**: Edge VLA deployment (Fig. 1) + $\pi_{0.5}$ LIBERO Goal 100-episode quantization vs. bit-sparsity analysis (Fig. 2).
  2. **BG-Sparse Computing & DSP Packing**: Compensated 2-bit BG skipping + Pareto-optimal `2×3` DSP48E1 packing DSE (`-32.8%` power vs. soft, `-33.6%` DSPs vs. `2×2`) & ACC16 (Fig. 3).
  3. **Pipelined Dataflow for Skewed Sparsity**: Intra-/inter-operator BG sparsity skew (Fig. 4) + high-sparsity pipeline stall Gantt chart & L64 Snapshot / Weight Reuse solution (Fig. 5) + `10×256` core architecture with 2-sentence RZG/6-CR engineering note (Fig. 6).
  4. **Experimental Results**: Core-only Table I + 3-stage progressive ablation (`D1 Dense`, `D2 +Skip`, `D3 +Reuse & Snapshot`) across the 17-point sparsity sweep and captured $\pi_{0.5}$ Block 9 (Fig. 7) + Table II prior-work comparison with Core $\text{EDAP}/N_{\rm MAC}^2$.
  5. **Conclusion**.
- `figures/fig1_edge_vla.{png,pdf}` .. `fig7_evaluation.{png,pdf}` — Unified-style Nano Banana reference figures (both `.png` for Visio redrawing and `.pdf` for LaTeX compilation).
- `EXPERIMENT_PLAN.md` — Prioritized follow-up experiments for final submission alignment.
- `EVIDENCE.md` — Full data provenance and exact Table II $\text{EDAP}/N_{\rm MAC}^2$ derivations.
- `scripts/audit.py` — Automated verification of figures, citations, Table II EDAP, and zero top-level/on-chip metric leaks.
- `overleaf.zip` — Self-contained Overleaf upload bundle.
