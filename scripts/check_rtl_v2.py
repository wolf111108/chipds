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
PROFILES = {"2x16": (2, 16), "4x32": (4, 32), "2x48": (2, 48), "8x256": (8, 256)}


def check_profile(name: str, show_diagnostics: bool, synthesis: bool = False) -> bool:
    tokens, channels = PROFILES[name]
    driver = Driver()
    driver.addStandardArgs()
    driver.setTerminalColorsEnabled(False)
    command = (
        "slang -f rtl_v2/filelist_v2.f --top bsc_accel_v2 -Weverything "
        f"-DV2_P={tokens} -DV2_C={channels} -DV2_USE_DSP48E1=0"
    )
    if synthesis:
        command += " -DSYNTHESIS"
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
    exhaustive_case_warnings = 0
    assertion_only_warnings = 0
    # These named observations feed simulation assertions only. Synthesis
    # removes the checks and may prune their drivers; no functional consumer
    # is promised. Keep this list exact rather than waiving unused nets globally.
    assertion_observers = {
        'rtl_v2/bsc_accel_v2.v': {'mac_retire_payload', 'reader_empty'},
        'rtl_v2/bsc/bsc_frontend.v': {'release_seq'},
        'rtl_v2/bsc/bsc_prepare_bank.v': {'tile_meta'},
        'rtl_v2/compute/dsp_mac_array.v': {'commit_valid', 'core_done'},
    }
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
        message = driver.diagEngine.formatMessage(diagnostic)
        assertion_only = (synthesis and warning in ('unused-net', 'unused-but-set-net')
                          and any("'" + name + "'" in message
                                  for name in assertion_observers.get(filename, ())))
        # COND-04 deliberately omits default for ALL four 2-bit region
        # encodings. Waive only these structurally checked case statements,
        # never all warnings in a reused source or all case-default warnings.
        line = source_manager.getLineNumber(location)
        inherited = False
        if warning == "case-default" and filename == "rtl_v2/memory/operand_store.v":
            lines = (ROOT / filename).read_text().splitlines()
            region_case = lines[line-1].strip() == "case (load_region)"
            block = "\n".join(lines[line-1:]).split("endcase", 1)[0]
            import re
            labels = re.findall(r"2'd([0-3]):", block)
            declared_two_bits = "wire [1:0]   load_region" in "\n".join(lines)
            inherited = region_case and declared_two_bits and sorted(labels) == ["0", "1", "2", "3"]
        if diagnostic.isError():
            errors += 1
        elif inherited:
            exhaustive_case_warnings += 1
        elif assertion_only:
            assertion_only_warnings += 1
        else:
            new_warnings += 1
        if show_diagnostics or not (inherited or assertion_only):
            line = source_manager.getLineNumber(location)
            message = driver.diagEngine.formatMessage(diagnostic)
            label = "error" if diagnostic.isError() else "warning"
            print(f"{filename}:{line}: {label}: {message} [{warning}]")

    print(f"{name}: errors={errors}, new_warnings={new_warnings}, "
          f"documented_exhaustive_case_diagnostics={exhaustive_case_warnings}, "
          f"assertion_only_unused={assertion_only_warnings}")
    return errors == 0 and new_warnings == 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", choices=["all", *PROFILES], default="all")
    parser.add_argument("--show-diagnostics", action="store_true",
                        help="print all compiler diagnostics (no warning waivers)")
    parser.add_argument("--synthesis", action="store_true",
                        help="parse with simulation assertions excluded; does not run synthesis")
    args = parser.parse_args()
    os.chdir(ROOT)
    print(f"pyslang {pyslang.__version__}; production sources only; no simulation")
    selected = PROFILES if args.profile == "all" else [args.profile]
    results = [check_profile(name, args.show_diagnostics, args.synthesis) for name in selected]
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
