#!/usr/bin/env python3
"""Check HDL/document coverage, port tables, links, sources, and wave assets."""
import hashlib
import json
import re
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path
from build_docs import ROOT, OUT, inventory
from reviewed_specs import SPECS


def main():
    inv=json.loads((OUT/'inventory.json').read_text())
    units=inventory()
    assert inv['units']==units,'HDL declarations or bytes changed; regenerate and review semantics'
    assert len(units)==38 and Counter(x['kind'] for x in units)=={'module':33,'interface':4,'program':1}
    port_count=0
    expected_waves=set()
    for m in units:
        page=OUT/'modules'/f"{m['id']}.md"
        text=page.read_text()
        actual=re.findall(r'^\| `([A-Za-z_]\w*)` \| (input|output|inout) \|',text,re.M)
        assert actual==[(p['name'],p['direction']) for p in m['ports']],m['id']
        port_count+=len(actual)
        assert hashlib.sha256((ROOT/m['path']).read_bytes()).hexdigest()==m['source_sha256']
        for i,w in enumerate(SPECS[m['id']]['waves'],1):
            stem=m['id']+('' if len(SPECS[m['id']]['waves'])==1 else f'_{i}')
            expected_waves.add(stem)
            src=OUT/'waves'/f'{stem}.json'
            svg=OUT/'waves'/f'{stem}.svg'
            d=json.loads(src.read_text())
            assert d==w['diagram'],stem
            lengths={len(l['wave']) for l in d['signal']}
            assert len(lengths)==1,(stem,lengths)
            for lane in d['signal']:
                assert lane['wave'].count('=')==len(lane.get('data',[])),stem
            root=ET.parse(svg).getroot()
            assert root.tag.endswith('svg') and float(root.attrib['width'])>0 and float(root.attrib['height'])>0
            assert '<script' not in svg.read_text(),stem
    assert {p.stem for p in (OUT/'waves').glob('*.json')}==expected_waves
    assert {p.stem for p in (OUT/'waves').glob('*.svg')}==expected_waves
    links=0
    pages=[ROOT/'README.md',*(p for p in OUT.rglob('*.md') if 'node_modules' not in p.relative_to(OUT).parts)]
    for page in pages:
        for target in re.findall(r'\]\(([^)]+)\)',page.read_text()):
            if re.match(r'^[a-z]+://|^#',target):continue
            if page==ROOT/'README.md' and not target.startswith('docs/interfaces/'):
                continue  # Only the new index entry is in this documentation change.
            path,_,fragment=target.partition('#')
            resolved=(page.parent/path).resolve()
            assert resolved.is_relative_to(ROOT),target
            assert resolved.is_file(),(page,target)
            if fragment.startswith('L'):
                nums=re.findall(r'L(\d+)',fragment)
                assert all(1<=int(n)<=len(resolved.read_text().splitlines()) for n in nums),(page,target)
            links+=1
    print(json.dumps({'status':'PASS','units':len(units),'module_count':33,'interface_count':4,'program_count':1,
                      'ports':port_count,'timing_diagrams':len(expected_waves),'local_links':links,
                      'scope':'documentation coverage and asset integrity; no RTL simulation claim'},ensure_ascii=False,indent=2))


if __name__=='__main__': main()
