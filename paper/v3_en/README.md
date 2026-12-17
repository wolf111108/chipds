# Revision 3 (`v3_en`) — IEEE TCAS-II Manuscript

Final target architecture: **`10×256` @ 200 MHz (VC709) + `KV-INT4` + `rzg_pblock_6cr` (`V2_ROW_ZERO_GATE` + 6-CR compact Pblock)**.

All reported resources, power, energy, energy efficiency, and $\text{EDAP}/N_{\rm MAC}^2$ figures in this manuscript are **strictly core (`u_dut`) numbers** (top-level wrapper logic and static chip power are excluded).

## Structure

- `main.tex` — IEEEtran two-column manuscript entry point (`annotated.tex` enables paragraph IDs).
- `sections/00_abstract.tex` .. `06_conclusion.tex` — 6-section brief following the `v2_en` argument flow, upgraded with `10×256`, `KV-INT4`, `V2_ROW_ZERO_GATE + 6-CR`, full-block $\pi_{0.5}$ Block 9 gate-level SAIF results, and Table II Core $\text{EDAP}/N_{\rm MAC}^2$.
- `references.tex` — Bibliography (adds $\pi_{0.5}$ alongside SmolVLA, DiTPA, and TCAS-II baselines).
- `scripts/figures.py` — Regenerates all 6 vector PDF + SVG figures and `figures/derived.json` directly from archived CSVs with assertions.
- `scripts/audit.py` — Verifies figure completeness, citation resolution, zero top-level/on-chip metric leaks, Table II EDAP presence, and PDF page limit (when compiled).
- `EVIDENCE.md` — Complete traceability ledger and exact Table II $\text{EDAP}/N_{\rm MAC}^2$ derivation.
- `overleaf.zip` — Self-contained Overleaf upload bundle (`main.tex`, `IEEEtran.cls`, `references.tex`, `sections/*.tex`, `figures/*.pdf`).

## Build

```bash
# Regenerate figures
/home/lfwang/.conda/envs/chipds/bin/python3 scripts/figures.py

# Run source & core-only audit
python3 scripts/audit.py

# Compile PDF (on a host with TeX Live / Overleaf)
latexmk -pdf -interaction=nonstopmode main.tex
```
