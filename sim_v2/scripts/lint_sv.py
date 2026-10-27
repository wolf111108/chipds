#!/usr/bin/env python3
"""Compile and elaborate the actual UVM sources with slang; never simulate them."""
import argparse
import os
from pathlib import Path
import shlex
import sys

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target', choices=['system', 'units', 'all'], default='all')
    parser.add_argument('--uvm-home', default=os.environ.get('UVM_HOME'))
    parser.add_argument('--p', type=int, default=8)
    parser.add_argument('--c', type=int, default=256)
    args = parser.parse_args()
    if args.p not in (2, 4, 8) or args.c < 16 or args.c > 256 or args.c % 16:
        parser.error('supported profiles: P in 2/4/8; C in 16..256, multiple of 16')
    if not args.uvm_home or not (Path(args.uvm_home) / 'src/uvm_pkg.sv').is_file():
        print('TOOL_MISSING: supply --uvm-home or UVM_HOME (Accellera root containing src/uvm_pkg.sv)', file=sys.stderr)
        return 2
    try:
        import pyslang
        from pyslang.driver import Driver
    except ImportError:
        print('TOOL_MISSING: pip install -r sim_v2/requirements-lint.txt', file=sys.stderr)
        return 2
    uvm_src = Path(args.uvm_home).resolve() / 'src'
    os.chdir(ROOT)
    success = True
    for target in (['system', 'units'] if args.target == 'all' else [args.target]):
        # Expand our simple filelist here; don't depend on compiler command-file dialects.
        sources = []
        for line in (ROOT / f'sim_v2/filelists/{target}.f').read_text().splitlines():
            line = line.strip()
            if line and not line.startswith(('#', '//')):
                sources.extend(shlex.split(line))
        flags = ['slang', '--single-unit', '--timescale', '1ns/1ps', '--top', f'tb_{target}',
                 f'+incdir+{uvm_src}', '+define+UVM_NO_DPI',
                 f'+define+SIM_V2_P={args.p}', f'+define+SIM_V2_C={args.c}',
                 str(uvm_src / 'uvm_pkg.sv'), *sources]
        driver = Driver()
        driver.addStandardArgs()
        ok = (driver.parseCommandLine(shlex.join(flags)) and driver.processOptions()
              and driver.parseAllSources() and driver.runFullCompilation())
        print(f'SIM_V2_STATIC_{"PASS" if ok else "FAIL"} target={target} P={args.p} C={args.c} pyslang={pyslang.__version__}')
        success = success and ok
    return 0 if success else 1


if __name__ == '__main__':
    raise SystemExit(main())

