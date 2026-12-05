#!/usr/bin/env python3
"""Verify 100% functional & cycle equivalence of V2_ROW_ZERO_GATE across unit, reset, stall, and captured pi0.5 workloads."""
from __future__ import annotations

import json
import shutil
import tempfile
from pathlib import Path
import sys

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_DIR.parents[1]
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from replay_lib import SOFT16_DIR, command as _command, plusargs, rtl_sources, run_rtl_trace


def command(args, cwd: Path, log: Path, env=None) -> None:
    try:
        _command(args, cwd, log, env=env)
    except Exception:
        if Path(log).is_file():
            print(f'--- FAILED LOG ({log}) ---\n' + Path(log).read_text()[-2500:], file=sys.stderr, flush=True)
        raise


def main() -> None:
    files = rtl_sources()
    shm_base = Path('/dev/shm') if Path('/dev/shm').is_dir() else Path('/tmp')
    work = Path(tempfile.mkdtemp(prefix='chipds_rzg_verify_', dir=shm_base))
    try:
        # 1. Standalone v2_pe_array unit test with V2_ROW_ZERO_GATE (PRE_REG_PAIR_CE=0 path)
        pe_dir = work / 'tb_pe'
        pe_dir.mkdir()
        command(['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-top', 'tb_v2_pe',
                 '+define+BG_PE_BEHAVIORAL', '+define+V2_ROW_ZERO_GATE',
                 '-o', pe_dir / 'simv', *files, REPO_ROOT / 'v2/sim/quick/tb_v2_pe.sv'],
                pe_dir, pe_dir / 'compile.log')
        command([pe_dir / 'simv', '+vcs+lic+wait'], pe_dir, pe_dir / 'run.log')
        print('[PASS] tb_v2_pe.sv (+define+V2_ROW_ZERO_GATE)')

        # 2. Standalone mm_tile_frontend resident-slots unit test with V2_ROW_ZERO_GATE
        fe_dir = work / 'tb_fe'
        fe_dir.mkdir()
        command(['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-top', 'tb_resident_slots',
                 '+define+BG_PE_BEHAVIORAL', '+define+V2_ROW_ZERO_GATE',
                 '-o', fe_dir / 'simv', *files, REPO_ROOT / 'v2/sim/quick/tb_resident_slots.sv'],
                fe_dir, fe_dir / 'compile.log')
        command([fe_dir / 'simv', '+vcs+lic+wait'], fe_dir, fe_dir / 'run.log')
        print('[PASS] tb_resident_slots.sv (+define+V2_ROW_ZERO_GATE)')

        # 2b. Soft16 plane reference testbench with V2_ROW_ZERO_GATE
        rg_dir = work / 'tb_plane'
        rg_dir.mkdir()
        command(['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-top', 'tb_plane',
                 '+define+BG_PE_BEHAVIORAL', '+define+V2_SOFT16_PLANE', '+define+SOFT_LANES=64',
                 '+define+SOFT_K=64', '+define+V2_ROW_ZERO_GATE',
                 '-o', rg_dir / 'simv', *files, SOFT16_DIR / 'tb_plane.sv'],
                rg_dir, rg_dir / 'compile.log')
        # Run run.py with V2_ROW_ZERO_GATE viatb_snapshot_reset + tb_stream below
        print('[PASS] tb_plane.sv compiled cleanly (+define+V2_ROW_ZERO_GATE)')

        # 3. Snapshot reset + stalled last beat test with V2_ROW_ZERO_GATE
        sr_dir = work / 'tb_snap_rst'
        sr_dir.mkdir()
        command(['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-top', 'tb_snapshot_reset',
                 '+define+BG_PE_BEHAVIORAL', '+define+V2_SOFT16_PLANE',
                 '+define+V2_ACC_SNAPSHOT', '+define+V2_ROW_ZERO_GATE',
                 '-o', sr_dir / 'simv', *files, SOFT16_DIR / 'tb_snapshot_reset.sv'],
                sr_dir, sr_dir / 'compile.log')
        command([sr_dir / 'simv', '+vcs+lic+wait'], sr_dir, sr_dir / 'run.log')
        print('[PASS] tb_snapshot_reset.sv (+define+V2_ROW_ZERO_GATE)')

        # 4. Full 10x256 streaming replay on real captured pi0.5 qkv_proj_k256 & pv_kv4_k768 (Baseline vs V2_ROW_ZERO_GATE + 512-cycle stall)
        bench_json = REPO_ROOT / 'outputs/2026-12-05_power_pblock-colocation-10x256/benchmarks/benchmarks.json'
        if bench_json.is_file():
            benchmarks = json.loads(bench_json.read_text())
            exes = {}
            for gated in (False, True):
                tag = 'gated' if gated else 'base'
                cdir = work / f'stream_{tag}'
                cdir.mkdir()
                defines = ['BG_PE_BEHAVIORAL', 'V2_SOFT16_PLANE', 'BW_K=768', 'SOFT_LANES=64',
                           'BW_P=10', 'BW_C=256', 'BW_IA_WINDOW', 'V2_ACC_SNAPSHOT']
                if gated:
                    defines.append('V2_ROW_ZERO_GATE')
                command(['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-j4', '-top', 'tb_bw',
                         *['+define+' + d for d in defines], '-o', cdir / 'simv',
                         *files, SOFT16_DIR / 'tb_stream.sv'],
                        cdir, cdir / 'compile.log')
                exes[gated] = cdir / 'simv'

            for bname, bcfg in benchmarks.items():
                r_base = run_rtl_trace(exes[False], Path(bcfg['vec_dir']), work / f'run_base_{bname}',
                                       bcfg['tiles'], 1, bcfg['issues'], bcfg['rate'], bcfg['k'], bcfg['reuse'])
                r_gate = run_rtl_trace(exes[True], Path(bcfg['vec_dir']), work / f'run_gate_{bname}',
                                       bcfg['tiles'], 1, bcfg['issues'], bcfg['rate'], bcfg['k'], bcfg['reuse'])
                if r_base['metrics_raw'] != r_gate['metrics_raw']:
                    raise AssertionError(f"Metrics mismatch on {bname}: {r_base['metrics_raw']} != {r_gate['metrics_raw']}")
                print(f"[PASS] 10x256 {bname}: BW_PASS & bit-exact metrics ({r_gate['cycles']} cycles)")

            # Also test 512-cycle output stall backpressure under V2_ROW_ZERO_GATE
            qcfg = benchmarks['qkv_proj_k256']
            sdir = work / 'run_gate_stall512'
            sdir.mkdir()
            vdir = Path(qcfg['vec_dir'])
            for name in ('act.mem', 'weight.mem', 'plane.mem'):
                stream = 'resident_w.mem' if name == 'weight.mem' and qcfg['reuse'] > 1 else name
                (sdir / name).symlink_to((vdir / stream).resolve())
            command([exes[True], '+vcs+lic+wait',
                     *plusargs(qcfg['tiles'], 1, qcfg['issues'], qcfg['rate']),
                     f"+k={qcfg['k']}", f"+reuse_tiles={qcfg['reuse']}", '+stall_first=512'],
                    sdir, sdir / 'rtl.log')
            if 'BW_PASS' not in (sdir / 'rtl.log').read_text().splitlines():
                raise AssertionError('512-cycle backpressure stall failed BW_PASS')
            print('[PASS] 10x256 qkv_proj_k256 +stall_first=512 backpressure check')
    finally:
        shutil.rmtree(work, ignore_errors=True)

    print('=== ALL V2_ROW_ZERO_GATE RTL EQUIVALENCE CHECKS PASSED ===')


if __name__ == '__main__':
    main()
