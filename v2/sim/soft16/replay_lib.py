"""Reusable soft16 RTL streaming compilation, execution, and file I/O helpers."""
from __future__ import annotations

import csv
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

from run import ROOT

SOFT16_DIR = Path(__file__).resolve().parent
BW_DIR = SOFT16_DIR.parent / 'bandwidth'
if str(BW_DIR) not in sys.path:
    sys.path.insert(0, str(BW_DIR))
from sweep import CLOCK_PERIOD_NS, RATES, plot, prepare as prepare_phasep_summary  # noqa: E402


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with Path(path).open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def save_csv(path: Path, rows: list[dict]) -> None:
    with Path(path).open('w', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)


def write_json(path: Path, data) -> None:
    Path(path).write_text(json.dumps(data, indent=2) + '\n')


def atomic_json(path: Path, data) -> None:
    path = Path(path)
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(data, indent=2) + '\n')
    tmp.replace(path)


def plusargs(tiles: int, skip: int, expect_issues: int, rate: int) -> list[str]:
    return [f'+tiles={tiles}', f'+skip={int(skip)}', f'+issues={expect_issues}', f'+gbps={rate}']


def command(args, cwd: Path, log: Path, env=None) -> None:
    with Path(log).open('w') as f:
        result = subprocess.run(list(map(str, args)), cwd=cwd, env=env,
                                stdout=f, stderr=subprocess.STDOUT)
    if result.returncode:
        raise RuntimeError(f'command failed ({result.returncode}), see {log}')


def rtl_sources() -> list[Path]:
    return [ROOT / line.strip() for line in (ROOT / 'v2/rtl/files.f').read_text().splitlines()
            if line.strip() and not line.startswith('#')]


def compile_replay(out: Path, k: int, lanes: int, sim: str,
                   ia_window: bool = False, snapshot: bool = False,
                   p: int = 8, c: int = 256) -> list:
    """Build tb_stream.sv once per geometry/feature set. +k=<1..768> selects runtime K."""
    exe = Path(out).resolve() / 'simv'
    defines = ['BG_PE_BEHAVIORAL', 'V2_SOFT16_PLANE', f'BW_K={k}', f'SOFT_LANES={lanes}',
               f'BW_P={p}', f'BW_C={c}']
    if ia_window:
        defines.append('BW_IA_WINDOW')
    if snapshot:
        defines.append('V2_ACC_SNAPSHOT')
    if sim == 'vcs':
        compile_cmd = ['vcs', '-full64', '-sverilog', '-top', 'tb_bw', *['+define+' + d for d in defines]]
        run_cmd = [exe]
    elif sim == 'iverilog':
        compile_cmd = ['iverilog', '-g2012', '-s', 'tb_bw', *['-D' + d for d in defines]]
        run_cmd = ['vvp', exe]
    elif sim == 'verilator':
        compile_cmd = ['verilator', '--binary', '--timing', '--top-module', 'tb_bw', '-Wno-fatal',
                       '-j', os.environ.get('VERILATOR_JOBS', '2'), *['-D' + d for d in defines]]
        run_cmd = [exe]
    else:
        raise ValueError(f'unknown simulator {sim!r}')
    command([*compile_cmd, '-o', exe, *rtl_sources(), SOFT16_DIR / 'tb_stream.sv'], out, Path(out) / 'compile.log')
    return run_cmd


def compile_rtl_pair(out: Path, p: int = 10, c: int = 256, lanes: int = 64, *,
                     snapshots=(False, True), row_zero_gate=False) -> dict[bool, Path]:
    """Compile wide-IA-window serial and snapshot VCS RTL executables in parallel-ready subdirs."""
    rtl_dir = Path(out) / 'compile_rtl'
    rtl_dir.mkdir(parents=True, exist_ok=True)
    files = rtl_sources()
    exes = {}
    for snapshot in snapshots:
        tag = 'snapshot' if snapshot else 'serial'
        work = rtl_dir / (tag + '_row_zero_gate' if row_zero_gate else tag)
        work.mkdir(exist_ok=True)
        exe = work / 'simv'
        if not exe.is_file():
            defines = ['BG_PE_BEHAVIORAL', 'V2_SOFT16_PLANE', 'BW_K=768', f'SOFT_LANES={lanes}',
                       f'BW_P={p}', f'BW_C={c}', 'BW_IA_WINDOW']
            if row_zero_gate:
                defines.append('V2_ROW_ZERO_GATE')
            if snapshot:
                defines.append('V2_ACC_SNAPSHOT')
            cmd = ['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-j4', '-top', 'tb_bw',
                   *['+define+' + d for d in defines], '-o', exe, *files, SOFT16_DIR / 'tb_stream.sv']
            command(cmd, work, work / 'compile.log')
        exes[snapshot] = exe
    return exes


def run_rtl_trace(exe: Path, vec_dir: Path, work: Path, tiles: int, skip: int, expect_issues: int,
                  rate: int, k: int, reuse: int, *, p: int = 10, c: int = 256, pv_windows: bool = False) -> dict:
    """Run one streaming RTL simulation and verify scoreboard + cycle accounting."""
    work = Path(work)
    vec_dir = Path(vec_dir)
    work.mkdir(parents=True, exist_ok=True)
    for name in ('act.mem', 'weight.mem', 'plane.mem'):
        stream = 'resident_w.mem' if name == 'weight.mem' and reuse > 1 else name
        link = work / name
        if not link.exists():
            link.symlink_to((vec_dir / stream).resolve())
    args = [exe, '+vcs+lic+wait', *plusargs(tiles, skip, expect_issues, rate), f'+k={k}', f'+reuse_tiles={reuse}']
    if pv_windows:
        args.append('+pv_windows')
    log_path = work / 'rtl.log'
    command(args, work, log_path)
    log = log_path.read_text()
    if 'BW_PASS' not in log.splitlines():
        raise ValueError(f'RTL scoreboard failed in {log_path}')
    transfers = re.search(r'^INPUT_WRITES ia=(\d+) weight=(\d+)$', log, re.M)
    overlap = re.search(r'^OVERLAP compute_drain=(\d+) ', log, re.M)
    metrics_raw = (work / 'metrics.txt').read_text().strip()
    start, end, issues, comp, drain, load, ctrl, lc, ld, writes = map(int, metrics_raw.split())
    cycles = end - start
    ia, weight = map(int, transfers.groups())
    concurrent = int(overlap[1])
    if cycles != comp + drain - concurrent + load + ctrl or issues != expect_issues:
        raise ValueError(f'RTL accounting mismatch in {work}')
    points = {}
    if pv_windows:
        for line in log.splitlines():
            if line.startswith('PV_POINT '):
                vals = list(map(int, line.split()[1:]))
                points[vals[0]] = dict(tile=vals[0], cycle=vals[1], issues=vals[2], beats=vals[3])
    return dict(
        metrics_raw=metrics_raw,
        start=start,
        end=end,
        cycles=cycles,
        issues=issues,
        compute_cycles=comp,
        drain_cycles=drain,
        compute_drain_overlap=concurrent,
        load_only_cycles=load,
        control_cycles=ctrl,
        load_compute_overlap=lc,
        load_drain_overlap=ld,
        ia_writes=ia,
        weight_writes=weight,
        ia_bytes=ia * p * 16,
        weight_bytes=weight * (c // 2),
        points=points,
    )
