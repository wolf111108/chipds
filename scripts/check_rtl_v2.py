#!/usr/bin/env python3
"""Parse, elaborate and statically inspect production RTL only.

This is a basic source check, not a simulation or functional verification.
Install the compiler binding with: python -m pip install pyslang==12.1.0
Run from any directory: python scripts/check_rtl_v2.py [--profile 2x16]
"""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import sys

try:
    import pyslang
    from pyslang.analysis import AnalysisManager
    from pyslang.driver import Driver
except ImportError:
    raise SystemExit("Install the source checker: python -m pip install pyslang==12.1.0")

ROOT = Path(__file__).resolve().parents[1]
PROFILES = {"2x16": (2, 16), "4x32": (4, 32), "8x256": (8, 256)}
# These warnings are in unchanged production DSP sources explicitly reused by
# spec M09. Do not suppress other warnings merely because they live there.
REUSED_DSP = {
    "rtl/dsp/dsp48e1_mul_model.sv",
    "rtl/dsp/bg_dsp_pack_2x2.sv",
    "rtl/dsp/bg_dsp_mac_2x2.sv",
}
REUSED_WARNINGS = {"arith-op-mismatch", "sign-conversion", "sign-compare"}


def check_profile(name: str, show_diagnostics: bool) -> bool:
    tokens, channels = PROFILES[name]
    driver = Driver()
    driver.addStandardArgs()
    driver.setTerminalColorsEnabled(False)
    command = (
        "slang -f rtl_v2/filelist_v2.f --top bsc_accel_v2 -Weverything "
        f"-DV2_P={tokens} -DV2_C={channels} -DV2_USE_DSP48E1=0"
    )
    if not driver.parseCommandLine(command):
        return False
    if not driver.processOptions() or not driver.parseAllSources():
        driver.reportParseDiags()
        return False

    compilation = driver.createCompilation()
    diagnostics = list(compilation.getAllDiagnostics())
    analysis = AnalysisManager(driver.analysisOptions)
    analysis.analyze(compilation)
    diagnostics.extend(analysis.getDiagnostics())
    source_manager = compilation.sourceManager
    errors = 0
    new_warnings = 0
    reused_warnings = 0
    for diagnostic in diagnostics:
        location = source_manager.getFullyExpandedLoc(diagnostic.location)
        filename = source_manager.getFileName(location)
        path = Path(filename)
        if path.is_absolute():
            try:
                filename = path.relative_to(ROOT).as_posix()
            except ValueError:
                filename = path.as_posix()
        else:
            filename = path.as_posix()
        warning = driver.diagEngine.getOptionName(diagnostic.code)
        inherited = (not diagnostic.isError()
                     and filename in REUSED_DSP and warning in REUSED_WARNINGS)
        if diagnostic.isError():
            errors += 1
        elif inherited:
            reused_warnings += 1
        else:
            new_warnings += 1
        if show_diagnostics or not inherited:
            line = source_manager.getLineNumber(location)
            message = driver.diagEngine.formatMessage(diagnostic)
            label = "error" if diagnostic.isError() else "warning"
            print(f"{filename}:{line}: {label}: {message} [{warning}]")

    print(f"{name}: errors={errors}, new_warnings={new_warnings}, "
          f"reused_DSP_warnings={reused_warnings}")
    return errors == 0 and new_warnings == 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", choices=["all", *PROFILES], default="all")
    parser.add_argument("--show-diagnostics", action="store_true",
                        help="also print inherited DSP signed/type diagnostics")
    args = parser.parse_args()
    os.chdir(ROOT)
    print(f"pyslang {pyslang.__version__}; production sources only; no simulation")
    selected = PROFILES if args.profile == "all" else [args.profile]
    results = [check_profile(name, args.show_diagnostics) for name in selected]
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
