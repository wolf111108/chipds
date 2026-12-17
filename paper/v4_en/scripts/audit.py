#!/usr/bin/env python3
"""Audit Revision 4 sources (7 Nano Banana figures, citations, core-only rule, Table II EDAP)."""
import re
from pathlib import Path

P = Path(__file__).resolve().parents[1]
SECS = sorted((P / "sections").glob("*.tex"))
all_tex = "\n".join(s.read_text(encoding="utf-8") for s in SECS)

# 1. Verify all 7 figures exist in both .png (for Visio) and .pdf (for pdflatex)
figs = re.findall(r"\\(?:archfig|widefig)\{([^}]+)\}", all_tex)
assert len(figs) == 7, f"Expected 7 figures, found {len(figs)}: {figs}"
for f in figs:
    pdf_p = P / "figures" / f
    png_p = pdf_p.with_suffix(".png")
    assert pdf_p.exists(), f"Missing PDF figure: {pdf_p}"
    assert png_p.exists(), f"Missing PNG figure: {png_p}"

# 2. Verify all citations resolve in references.tex
refs_tex = (P / "references.tex").read_text(encoding="utf-8")
bibitems = set(re.findall(r"\\bibitem\{([^}]+)\}", refs_tex))
cites = {c.strip() for grp in re.findall(r"\\cite\{([^}]+)\}", all_tex) for c in grp.split(",")}
missing = cites - bibitems
assert not missing, f"Undefined citations: {missing}"

# 3. Strictly core-only rule: ensure zero top-level / on-chip wrapper numbers leaked
FORBIDDEN_TOP_NUMBERS = [
    "91,240", "91240", "150,967", "150967", "121,840", "121840",
    "91,166", "91166", "141,506", "141506", "121,766", "121766",
    "72,466", "72466", "103,066", "103066",
    "5.019", "22.699", "10.853", "10.85", "5.227", "23.639", "11.295",
    "38.463", "26.813", "32.384", "13.026",
]
leaks = [tok for tok in FORBIDDEN_TOP_NUMBERS if tok in all_tex]
assert not leaks, f"Top-level / on-chip numbers leaked into manuscript: {leaks}"

# 4. Verify Table II EDAP/N_MAC^2 and KV-INT4 3-stage core numbers
eval_tex = (P / "sections/04_evaluation.tex").read_text(encoding="utf-8")
assert r"\text{EDAP}/N_{\rm MAC}^2" in eval_tex, "Missing EDAP/N_MAC^2 in Table II / Section IV"
for required in ["9.68", "103.94", "474.8", "28.05", "11.47"]:
    assert required in eval_tex, f"Missing expected core metric {required} in Section IV"

# 5. Verify EXPERIMENT_PLAN.md exists
assert (P / "EXPERIMENT_PLAN.md").exists(), "Missing EXPERIMENT_PLAN.md"

print(f"PASS: 7 PNG+PDF Nano Banana figures verified, {len(cites)} citations resolved, 0 top-level leaks, EDAP/N_MAC^2 & EXPERIMENT_PLAN verified.")
