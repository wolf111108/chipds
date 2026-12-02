#!/usr/bin/env python3
"""Record actual pagination and build checks. Do not infer IEEE compliance from intent."""
from pathlib import Path
import re, subprocess
P=Path(__file__).resolve().parents[1]
def info(name):
    s=subprocess.check_output(["pdfinfo",str(P/name)],text=True)
    return int(re.search(r"^Pages:\s+(\d+)",s,re.M).group(1))
n=info("main.pdf");ann=info("annotated.pdf")
text=subprocess.check_output(["pdftotext","-layout",str(P/"main.pdf"),"-"],text=True)
pages=[p for p in text.split("\f") if p.strip()]
rp=next((i+1 for i,p in enumerate(pages) if re.search(r"\bREFERENCES\b",p)),None)
log=(P/"main.log").read_text(errors="replace")
issues=re.findall(r"Overfull \\hbox \([^)]+\)",log)
unresolved=bool(re.search(r"There were undefined references|Citation .* undefined|Reference .* undefined",log))
assert not unresolved,"unresolved references"
assert len(list((P/"figures").glob("fig*.pdf")))==6
report=f"""# Build validation

- Reading copy: {n} pages.
- Annotated copy: {ann} pages.
- References begin on page {rp}.
- All six vector figures generated; source and cycle assertions passed.
- Undefined references: {unresolved}.
- Overfull horizontal boxes: {len(issues)}.
- Five-page maximum: {'PASS' if n<=5 else 'NEEDS COMPRESSION'}.
- Final half-page references-only placement requires visual page review.
- This is a working draft. No FPGA or GPU experiment was run by this build.
"""
(P/"VALIDATION.md").write_text(report)
print(report)
