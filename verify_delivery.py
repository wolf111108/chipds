#!/usr/bin/env python3
"""Verify this delivery's file bytes. This does not execute RTL or verify design correctness."""
from __future__ import annotations
import hashlib
import json
from pathlib import Path
import sys


def main() -> int:
    root = Path(__file__).resolve().parent
    manifest_path = root / 'DELIVERY_MANIFEST.json'
    if not manifest_path.is_file():
        print('Missing DELIVERY_MANIFEST.json', file=sys.stderr)
        return 2
    manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    failures = []
    for name, expected in manifest['files'].items():
        path = (root / name).resolve()
        if not path.is_relative_to(root) or not path.is_file():
            failures.append(f'missing or unsafe path: {name}')
            continue
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        if actual != expected:
            failures.append(f'SHA256 mismatch: {name}')
    if failures:
        print('\n'.join(failures), file=sys.stderr)
        return 1
    print(f"DELIVERY_FILES_VERIFIED count={len(manifest['files'])}; functional status is in docs/board_v1/VERIFICATION.md")
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
