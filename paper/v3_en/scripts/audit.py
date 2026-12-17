#!/usr/bin/env python3
"""Audit Revision 3 sources (core-only rule, citations, figures) and compiled PDF if present."""
import re, sys, subprocess
from pathlib import Path

P = Path(__file__).resolve().parents[1]
SECS = sorted((P / "sections").glob("*.tex"))

# 1. Verify all 6 figures exist as PDF + SVG and are referenced in sections
all_tex = "\n".join(s.read_text(encoding="utf-8") for s in SECS)
figs = re.findall(r"\\archfig\{([^}]+)\}", all_tex)
assert len(figs) == 6, f"Expected 6 figures, found {len(figs)}: {figs}"
for f in figs:
    assert (P / "figures" / f).exists(), f"Missing figure {f}"
    svg = (P / "figures" / f).with_suffix(".svg")
    assert svg.exists(), f"Missing SVG {svg.name}"

# 2. Verify all citations exist in references.tex
refs_tex = (P / "references.tex").read_text(encoding="utf-8")
bibitems = set(re.findall(r"\\bibitem\{([^}]+)\}", refs_tex))
cites = set()
for grp in re.findall(r"\\cite\{([^}]+)\}", all_tex):
    for c in grp.split(","):
        cites.add(c.strip())
missing_cites = cites - bibitems
assert not missing_cites, f"Undefined citations: {missing_cites}"

# 3. Verify strictly core-only numbers (no leaked top-level / on-chip numbers!)
FORBIDDEN_TOP_NUMBERS = [
    "91,240", "91240", "150,967", "150967", "121,840", "121840",
    "91,166", "91166", "141,506", "141506", "121,766", "121766",
    "72,466", "72466", "103,066", "103066",
    "5.019", "22.699", "10.853", "10.85", "5.227", "23.639", "11.295",
    "5.195", "26.937", "14.756", "4.985", "25.849", "14.168",
]
leaks = [tok for tok in FORBIDDEN_TOP_NUMBERS if tok in all_tex]
assert not leaks, f"Top-level / on-chip numbers leaked into manuscript: {leaks}"

# 4. Verify Table II contains EDAP/N_MAC^2 and core-only final numbers
eval_tex = (P / "sections/05_evaluation.tex").read_text(encoding="utf-8")
assert r"\text{EDAP}/N_{\rm MAC}^2" in eval_tex, "Missing EDAP/N_MAC^2 in Section V"
assert "9.68" in eval_tex and "103.94" in eval_tex and "474.8" in eval_tex, "Missing final core metrics in Section V"

# 5. If main.pdf exists, check TCAS-II layout constraints
pdf = P / "main.pdf"
if pdf.exists():
    info = subprocess.check_output(["pdfinfo", str(pdf)], text=True)
    m = re.search(r"Pages:\s+(\d+)", info)
    pages = int(m.group(1))
    assert pages <= 5, f"Page limit exceeded: {pages} > 5"
    print(f"PDF audit OK: {pages} pages (<= 5)")
else:
    print("PDF not compiled locally (no pdflatex on host); source/figure/core-only audit OK.")

print(f"PASS: 6 figures verified, {len(cites)} citations resolved, 0 top-level/on-chip leaks, EDAP/N_MAC^2 present.")
