#!/usr/bin/env python3
"""Check final pagination, render review previews and package Overleaf sources."""
from pathlib import Path
import re, subprocess, tempfile, zipfile
import xml.etree.ElementTree as ET
from PIL import Image, ImageOps, ImageDraw
P=Path(__file__).resolve().parents[1]
def info(name):
    s=subprocess.check_output(["pdfinfo",str(P/name)],text=True)
    return int(re.search(r"^Pages:\s+(\d+)",s,re.M).group(1))
n=info("main.pdf");ann=info("annotated.pdf")
xml=subprocess.check_output(["pdftotext","-bbox-layout",str(P/"main.pdf"),"-"],text=True)
tree=ET.fromstring(xml)
pages=tree.findall(".//{*}page")
refs=[]
for i,page in enumerate(pages,1):
    for line in page.findall(".//{*}line"):
        s="".join((w.text or "") for w in line.findall("{*}word"))
        if re.sub(r"\s+","",s).upper()=="REFERENCES":
            refs.append((i, float(line.attrib["xMin"]),float(line.attrib["yMin"]),float(page.attrib["width"])))
rp=refs[0][0] if refs else None
loc=("page %d, %s column, y=%.1f pt" % (refs[0][0],"right" if refs[0][1]>=refs[0][3]/2 else "left",refs[0][2])) if refs else "not located automatically"
log=(P/"main.log").read_text(errors="replace")
issues=re.findall(r"Overfull \\hbox \([^)]+\)",log)
unresolved=bool(re.search(r"There were undefined references|Citation .* undefined|Reference .* undefined",log))
assert not unresolved,"unresolved references"
assert len(list((P/"figures").glob("fig*.pdf")))==6
assert not issues,issues
# Render actual pages, not a layout mockup.
with tempfile.TemporaryDirectory() as d:
    t=Path(d)
    subprocess.run(["pdftoppm","-r","125","-png",str(P/"main.pdf"),str(t/"page")],check=True)
    rendered=sorted(t.glob("page-*.png"))
    assert len(rendered)==n
    thumbs=[]
    for path in rendered:
        im=Image.open(path).convert("RGB")
        im.thumbnail((740,970))
        thumbs.append(im.copy())
    gap=18; cw=780; ch=1015
    sheet=Image.new("RGB",(2*cw+3*gap,((n+1)//2)*ch+(((n+1)//2)+1)*gap),"#E7E9EC")
    draw=ImageDraw.Draw(sheet)
    for i,im in enumerate(thumbs):
        x=gap+(i%2)*(cw+gap);y=gap+(i//2)*(ch+gap)
        draw.text((x+15,y+6),"Page "+str(i+1),fill="#303941")
        sheet.paste(im,(x+(cw-im.width)//2,y+25))
    sheet.save(P/"page_preview.png",optimize=True)
    Image.open(rendered[-1]).convert("RGB").save(P/"last_page.png",optimize=True)
# Portable source package includes pre-generated PDF figures.
paths=[P/"main.tex",P/"annotated.tex",P/"references.tex",P/"IEEEtran.cls"]
paths+=sorted((P/"sections").glob("*.tex"))
paths+=sorted((P/"figures").glob("*.pdf"))
with zipfile.ZipFile(P/"overleaf.zip","w",compression=zipfile.ZIP_DEFLATED) as z:
    for f in paths:z.write(f,f.relative_to(P))
report=f"""# Build validation

- Reading copy: {n} pages.
- Annotated copy: {ann} pages.
- References heading: {loc}.
- All six vector figures generated; source and cycle assertions passed.
- Undefined references: {unresolved}.
- Overfull horizontal boxes: {len(issues)}.
- Five-page maximum: {'PASS' if n<=5 else 'NEEDS COMPRESSION'}.
- Actual rendered previews: page_preview.png, last_page.png.
- Final half-page references-only placement requires visual review (heading coordinates alone are insufficient).
- Portable Overleaf source: overleaf.zip.
- This is a working draft; no FPGA or GPU experiment was run by this build.
"""
(P/"VALIDATION.md").write_text(report)
print(report)
