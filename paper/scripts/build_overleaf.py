#!/usr/bin/env python3
"""Package the editable paper; omit build by-products and preview bitmaps."""
from pathlib import Path
import hashlib
import json
import zipfile

PAPER = Path(__file__).resolve().parents[1]
EXCLUDE_SUFFIX = {'.aux', '.log', '.out', '.fls', '.fdb_latexmk', '.xdv', '.gz'}

def candidates():
    for path in sorted(PAPER.rglob('*')):
        if not path.is_file():
            continue
        relative = path.relative_to(PAPER)
        if relative.name in {'overleaf.zip', 'package_manifest.json'}:
            continue
        if path.suffix in EXCLUDE_SUFFIX or '__pycache__' in relative.parts:
            continue
        if relative.parts[:2] == ('figures', 'previews'):
            continue
        yield path

def main():
    files = list(candidates())
    entries = []
    for path in files:
        data = path.read_bytes()
        entries.append({'path': str(path.relative_to(PAPER)), 'bytes': len(data),
                        'sha256': hashlib.sha256(data).hexdigest(),
                        'git_blob_sha1': hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()})
    manifest = PAPER/'package_manifest.json'
    manifest.write_text(json.dumps({'source_commit': 'a0301a517b99ab7554dd82f0411bb9b2f0946da0',
                                    'main_document': 'main.tex', 'compiler': 'XeLaTeX',
                                    'files': entries}, ensure_ascii=False, indent=2)+'\n')
    files.append(manifest)
    destination = PAPER/'overleaf.zip'
    with zipfile.ZipFile(destination, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as bundle:
        for path in files:
            info = zipfile.ZipInfo(str(path.relative_to(PAPER)), date_time=(2026, 11, 29, 12, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            bundle.writestr(info, path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(destination) as bundle:
        assert bundle.testzip() is None
        assert 'main.tex' in bundle.namelist()
    print(json.dumps({'zip': str(destination), 'entries': len(files), 'bytes': destination.stat().st_size,
                      'sha256': hashlib.sha256(destination.read_bytes()).hexdigest()}, ensure_ascii=False))

if __name__ == '__main__':
    main()
