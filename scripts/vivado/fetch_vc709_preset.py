#!/usr/bin/env python3
"""Fetch official VC709 J1 MIG configuration without editing vendor XML.
Run on a networked development machine. SHA256 mismatch is a hard failure.
"""
from pathlib import Path
import hashlib
import urllib.request
ROOT=Path(__file__).resolve().parents[2]
BASE='https://raw.githubusercontent.com/Xilinx/XilinxBoardStore/2022.2/boards/Xilinx/vc709/1.8/'
EXPECTED={'mig_j1.prj':'b04b11b6ac5048fd1a23512fb6c5c865a877ec04fef78347cb6e13cdd653731d',
          'LICENSE':'1172ac64342e03fc43331559614ba38e221447cdd019e3018bac1c0ea6d59375'}

def main():
    destination=ROOT/'boards/vc709/vendor';destination.mkdir(parents=True,exist_ok=True)
    for name,digest in EXPECTED.items():
        target=destination/name
        raw=target.read_bytes() if target.exists() else urllib.request.urlopen(BASE+name,timeout=30).read()
        actual=hashlib.sha256(raw).hexdigest()
        if actual!=digest:raise RuntimeError(f'{name}: expected {digest}, received {actual}')
        target.write_bytes(raw);print(name,actual)
if __name__=='__main__':main()
