#!/usr/bin/env python3
"""Run controlled 10x256 V2_ROW_ZERO_GATE 200 MHz route + full-SAIF gate power experiment."""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import csv
import json
import os
import re
import shutil
import sys
import tempfile
import threading
import zipfile
from pathlib import Path

import numpy as np

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_DIR.parents[1]
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from fixture import wire_registered_netlist, write_adapter
from replay_lib import (CLOCK_PERIOD_NS, SOFT16_DIR, atomic_json, command,
                        digest, plusargs, rtl_sources, run_rtl_trace,
                        save_csv, write_json)
from saif_power_lib import parse_components
from vectors import LANES, LINEAR_GROUPS, fused_entry, load_capture, pack_skip_rates, prepare, read_manifest

ROWS, COLS, HEADS = 10, 256, 8
RZG_ARMS = ('rzg_unconstrained', 'rzg_pblock_6cr')
BENCH_ORDER = ('qkv_proj_k256', 'down_proj_k256', 'pv_kv4_k768')


def quantize_int8_to_int4_symmetric_per_col(b_kn: np.ndarray) -> np.ndarray:
    bf = b_kn.astype(np.float32)
    scale = np.maximum(np.max(bf, axis=0, keepdims=True) / 7.0, -np.min(bf, axis=0, keepdims=True) / 8.0)
    scale = np.where(scale > 0.0, scale, 1.0)
    return np.ascontiguousarray(np.clip(np.round(bf / scale), -8, 7).astype(np.int8))


def parse_device_components(device_rpt_text: str) -> dict[str, float]:
    wanted = {
        'Clocks': 'clocks_w',
        'Slice Logic': 'slice_logic_w',
        'LUT as Logic': 'lut_logic_w',
        'Register': 'register_w',
        'CARRY4': 'carry4_w',
        'Signals': 'signals_w',
        'Block RAM': 'bram_w',
        'DSPs': 'dsps_w',
        'Static Power': 'static_w',
        'Total': 'total_w',
    }
    out = {}
    in_table = False
    saw_rows = False
    for line in device_rpt_text.splitlines():
        if line.strip() == '1.1 On-Chip Components':
            in_table = True
            saw_rows = False
            continue
        if in_table and saw_rows and line.strip().startswith('1.2 Power Supply Summary'):
            break
        if not in_table or not line.strip().startswith('|'):
            continue
        saw_rows = True
        parts = [p.strip() for p in line.strip().strip('|').split('|')]
        if len(parts) < 2:
            continue
        name, val = parts[0], parts[1]
        if name in wanted:
            out[wanted[name]] = 0.0 if val.startswith('<') else float(val)
    return out


def parse_cr_audit(audit_path: Path) -> dict:
    text = audit_path.read_text()
    m_cr = re.search(r'ACTIVE_CLOCK_REGIONS:\s*total_design=(\d+)\s*/\s*20,\s*u_dut=(\d+)\s*/\s*20', text)
    m_dsp = re.search(r'PE_DSP_GATING:\s*gated_cem=(\d+)\s*/\s*(\d+)', text)
    return dict(
        active_cr_total=int(m_cr[1]) if m_cr else None,
        active_cr_udut=int(m_cr[2]) if m_cr else None,
        pe_dsp_gated=int(m_dsp[1]) if m_dsp else None,
        pe_dsp_total=int(m_dsp[2]) if m_dsp else None,
    )


def parse_util_luts_ffs(util_path: Path) -> tuple[int, int]:
    text = util_path.read_text()
    m_lut = re.search(r'\|\s*Slice LUTs\s*\|\s*(\d+)\s*\|', text)
    m_ff = re.search(r'\|\s*Slice Registers\s*\|\s*(\d+)\s*\|', text)
    return (int(m_lut[1]) if m_lut else 0), (int(m_ff[1]) if m_ff else 0)


def compile_rtl_ab_pair(out: Path) -> dict[bool, Path]:
    """Compile baseline snapshot vs V2_ROW_ZERO_GATE snapshot RTL binaries."""
    rtl_dir = out / 'compile_rtl'
    rtl_dir.mkdir(parents=True, exist_ok=True)
    files = rtl_sources()
    exes = {}
    for rzg in (False, True):
        tag = 'rzg_snapshot' if rzg else 'base_snapshot'
        work = rtl_dir / tag
        work.mkdir(exist_ok=True)
        exe = work / 'simv'
        if not exe.is_file():
            defines = ['BG_PE_BEHAVIORAL', 'V2_SOFT16_PLANE', 'BW_K=768', f'SOFT_LANES={LANES}',
                       f'BW_P={ROWS}', f'BW_C={COLS}', 'BW_IA_WINDOW', 'V2_ACC_SNAPSHOT']
            if rzg:
                defines.append('V2_ROW_ZERO_GATE')
            cmd = ['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-j4', '-top', 'tb_bw',
                   *['+define+' + d for d in defines], '-o', exe, *files, SOFT16_DIR / 'tb_stream.sv']
            command(cmd, work, work / 'compile.log')
        exes[rzg] = exe
    return exes


def prepare_three_benchmarks(samples_zip: Path, work_dir: Path, rate: int) -> dict[str, dict]:
    """Prepare full-SAIF vectors + verify RTL cycle/output equivalence on qkv_proj, down_proj, and pv."""
    bench_dir = work_dir / 'benchmarks'
    done_meta = bench_dir / 'benchmarks.json'
    if done_meta.is_file():
        return json.loads(done_meta.read_text())

    bench_dir.mkdir(parents=True, exist_ok=True)
    extract_dir = bench_dir / 'extracted'
    if extract_dir.exists():
        shutil.rmtree(extract_dir)
    with zipfile.ZipFile(samples_zip) as zf:
        zf.extractall(extract_dir)
    src = extract_dir / 'candidates/expert'
    _, records = read_manifest(src)

    # 1. qkv_proj (K=256 tail group: 50 tiles)
    qkv_sources = [records[op] for op in LINEAR_GROUPS['qkv_proj']]
    qkv_entry = fused_entry('qkv_proj', qkv_sources, p=ROWS)
    qkv_vec_root = bench_dir / 'vectors/qkv_proj'
    if qkv_vec_root.exists():
        shutil.rmtree(qkv_vec_root)
    qkv_groups = prepare(src, qkv_vec_root, qkv_entry, paired=False, members=qkv_sources, p=ROWS, c=COLS)
    qkv_g256 = next(g for g in qkv_groups if g['k'] == 256)

    # 2. down_proj (K=256 tail group: 20 tiles, ~65.5% 10-row skip)
    down_sources = [records['down_proj']]
    down_entry = fused_entry('down_proj', down_sources, p=ROWS)
    down_vec_root = bench_dir / 'vectors/down_proj'
    if down_vec_root.exists():
        shutil.rmtree(down_vec_root)
    down_groups = prepare(src, down_vec_root, down_entry, paired=False, members=down_sources, p=ROWS, c=COLS)
    down_g256 = next(g for g in down_groups if g['k'] == 256)

    # 3. pv (KV-INT4 Scheme A, 8-head MQA M=400, K=768 main group: 80 tiles, ~98.5% 10-row skip)
    pv_src_dir = bench_dir / 'pv_kv4_src'
    pv_src_dir.mkdir(parents=True, exist_ok=True)
    a_pv, b_pv, bias_pv, _ = load_capture(src, records['pv'])
    b_pv4 = quantize_int8_to_int4_symmetric_per_col(b_pv)
    normal_pv4 = a_pv.astype(np.int32) @ b_pv4.astype(np.int32) + bias_pv
    pv_members = []
    for h in range(HEADS):
        fname = f'pv_h{h}.npz'
        fpath = pv_src_dir / fname
        np.savez(fpath, a_mk=a_pv, b_kn=b_pv4, rhs_bits=np.int8(4), bias_i32=bias_pv, normal_i32=normal_pv4)
        pv_members.append(dict(
            operator='pv', head=h, file=fname, sha256=digest(fpath),
            m=int(a_pv.shape[0]), k=int(a_pv.shape[1]), n=int(b_pv4.shape[1]),
            lhs_shape=[1, 1, int(a_pv.shape[0]), int(a_pv.shape[1])], rhs_bits=4,
            sample_lhs_skip=pack_skip_rates(a_pv, 8),
        ))
    pv_entry = fused_entry('pv', pv_members, p=ROWS)
    pv_vec_root = bench_dir / 'vectors/pv_kv4'
    if pv_vec_root.exists():
        shutil.rmtree(pv_vec_root)
    pv_groups = prepare(pv_src_dir, pv_vec_root, pv_entry, paired=False, members=pv_members, p=ROWS, c=COLS)
    pv_g768 = next(g for g in pv_groups if g['k'] == 768)

    shutil.rmtree(extract_dir, ignore_errors=True)

    rtl_exes = compile_rtl_ab_pair(bench_dir)
    specs = [
        ('qkv_proj_k256', qkv_vec_root / 'k256', qkv_g256),
        ('down_proj_k256', down_vec_root / 'k256', down_g256),
        ('pv_kv4_k768', pv_vec_root / 'k768', pv_g768),
    ]
    meta = {}
    for bname, vdir, grp in specs:
        r_base = run_rtl_trace(rtl_exes[False], vdir, bench_dir / f'rtl_base/{bname}',
                               grp['tiles'], 1, grp['skip_issues'], rate, grp['k'], grp['reuse_tiles'])
        r_rzg = run_rtl_trace(rtl_exes[True], vdir, bench_dir / f'rtl_rzg/{bname}',
                              grp['tiles'], 1, grp['skip_issues'], rate, grp['k'], grp['reuse_tiles'])
        if r_base['metrics_raw'] != r_rzg['metrics_raw']:
            raise ValueError(f"RTL baseline vs V2_ROW_ZERO_GATE metrics mismatch on {bname}: "
                             f"{r_base['metrics_raw']} != {r_rzg['metrics_raw']}")
        print(f"[RTL VERIFIED] {bname}: {r_rzg['cycles']} cycles (100% identical base vs V2_ROW_ZERO_GATE)", flush=True)
        meta[bname] = dict(
            vec_dir=str(vdir.resolve()),
            k=grp['k'], tiles=grp['tiles'], reuse=grp['reuse_tiles'],
            issues=grp['skip_issues'], dense_issues=grp['dense_issues'], rate=rate,
            cycles=r_rzg['cycles'], rtl_metrics_raw=r_rzg['metrics_raw'],
        )
    atomic_json(done_meta, meta)
    return meta


def compile_single_dcp_gate(arm_name: str, dcp: Path, work_root: Path, vivado_root: Path, shm_root: Path) -> Path:
    work = work_root / 'gate_compile' / arm_name
    work.mkdir(parents=True, exist_ok=True)
    exe = work / 'simv_gate'
    if (work / 'compiled.ok').is_file() and exe.is_file():
        return exe

    vivado = vivado_root / 'bin/vivado'
    glbl = vivado_root / 'data/verilog/src/glbl.v'
    unisims = vivado_root / 'data/verilog/src/unisims'
    unimacro = vivado_root / 'data/verilog/src/unimacro'
    retarget = vivado_root / 'data/verilog/src/retarget'
    scratch = Path(tempfile.mkdtemp(prefix=f'rzg_exp_{arm_name}_', dir=shm_root))
    try:
        export_tcl = f'''
open_checkpoint {{{dcp}}}
report_route_status -file {{{scratch / "route_status.rpt"}}}
report_timing_summary -delay_type min_max -report_unconstrained -file {{{scratch / "timing.rpt"}}}
write_verilog -force -mode funcsim {{{scratch / "core.v"}}}
exit
'''
        tcl_file = scratch / 'export_funcsim.tcl'
        tcl_file.write_text(export_tcl)
        command([vivado, '-mode', 'batch', '-nojournal', '-nolog', '-source', tcl_file],
                work, work / 'export.log')
        write_adapter(scratch / 'core.v', work / 'fixture.svh', ia_window=True, runtime_k=True)
        wire_registered_netlist(scratch / 'core.v', scratch / 'bound.v', ia_window=True)
        defines = ['BW_REGISTERED_FIXTURE', 'BW_NETLIST', 'BW_IA_WINDOW',
                   f'BW_P={ROWS}', f'BW_C={COLS}', 'BW_K=768', f'SOFT_LANES={LANES}', 'V2_ACC_SNAPSHOT']
        cmd = ['vcs', '-full64', '-sverilog', '+vcs+lic+wait', '-j8',
               '-top', 'tb_bw', '-top', 'glbl', '-top', 'vcs_saif_mon',
               f'+incdir+{work}',
               *['+define+' + d for d in defines],
               '-y', unisims, '-y', unimacro, '-y', retarget, '+libext+.v',
               glbl, scratch / 'bound.v', SOFT16_DIR / 'tb_stream.sv', SOFT16_DIR / 'vcs_saif_mon.sv',
               '-o', exe]
        command(cmd, work, work / 'compile_gate.log')
        (work / 'compiled.ok').touch()
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
    return exe


def eval_arm_case_power(arm_name: str, case_name: str, case_cfg: dict, gate_exe: Path, dcp: Path,
                        dest: Path, vivado_bin: Path, shm_root: Path, vivado_sem: threading.Semaphore) -> dict:
    done_json = dest / 'done.json'
    if done_json.is_file():
        cached = json.loads(done_json.read_text())
        if 'signals_w' in cached:
            return cached
    if not ((dest / 'device_power.rpt').is_file() and (dest / 'power.rpt').is_file() and (dest / 'summary.json').is_file()):
        dest.mkdir(parents=True, exist_ok=True)
        scratch = Path(tempfile.mkdtemp(prefix=f'saif_{arm_name}_{case_name}_', dir=shm_root))
        saif_path = scratch / 'core.saif'
        sub_env = dict(os.environ, TMPDIR=str(scratch))
        vec_dir = Path(case_cfg['vec_dir'])
        reuse = case_cfg['reuse']
        try:
            for name in ('act.mem', 'weight.mem', 'plane.mem'):
                stream = 'resident_w.mem' if name == 'weight.mem' and reuse > 1 else name
                (scratch / name).symlink_to((vec_dir / stream).resolve())
            args = [gate_exe, '+vcs+lic+wait',
                    *plusargs(case_cfg['tiles'], 1, case_cfg['issues'], case_cfg['rate']),
                    f"+k={case_cfg['k']}", f'+reuse_tiles={reuse}', f'+saif_out={saif_path}']
            command(args, scratch, dest / 'gate_sim.log', env=sub_env)
            gate_log = (dest / 'gate_sim.log').read_text()
            if 'BW_PASS' not in gate_log.splitlines() or not saif_path.is_file() or saif_path.stat().st_size == 0:
                raise ValueError(f'Gate BW_PASS or SAIF missing for {arm_name}/{case_name}')
            gate_metrics = (scratch / 'metrics.txt').read_text().strip()
            if gate_metrics != case_cfg['rtl_metrics_raw']:
                raise ValueError(f"Cycle mismatch in {arm_name}/{case_name}: {gate_metrics} != {case_cfg['rtl_metrics_raw']}")
            shutil.copy2(scratch / 'metrics.txt', dest / 'metrics.txt')
            with vivado_sem:
                command([vivado_bin, '-mode', 'batch', '-nojournal',
                         '-log', dest / 'vivado_power.log',
                         '-source', SOFT16_DIR / 'registered_power.tcl',
                         '-tclargs', 'report_saif', dcp, saif_path, dest],
                        scratch, dest / 'report_stdout.log', env=sub_env)
        finally:
            shutil.rmtree(scratch, ignore_errors=True)

    summary = json.loads((dest / 'summary.json').read_text())
    dev_comps = parse_device_components((dest / 'device_power.rpt').read_text())
    hier_comps = parse_components((dest / 'power.rpt').read_text(), summary['u_dut_dynamic_w'])
    t_us = case_cfg['cycles'] * CLOCK_PERIOD_NS / 1000.0
    res = dict(
        arm=arm_name,
        benchmark=case_name,
        cycles=case_cfg['cycles'],
        duration_us=t_us,
        **summary,
        **dev_comps,
        core_dynamic_energy_uj=summary['u_dut_dynamic_w'] * t_us,
        total_on_chip_energy_uj=summary['total_on_chip_w'] * t_us,
        pe_array_w=hier_comps['PE array'],
        weight_buf_w=hier_comps['Weight buffer'],
        ia_buf_w=hier_comps['IA buffer'],
        frontend_ctrl_w=hier_comps['Sparse frontend and operand control'],
        drain_fifo_w=hier_comps['Output drain and FIFO'],
        dequant_w=hier_comps['Dequantizers'],
        residual_w=hier_comps['Control, clocks and other residual'],
    )
    atomic_json(done_json, res)
    print(f"[POWER DONE] {arm_name} / {case_name}: u_dut={res['u_dut_dynamic_w']:.3f} W "
          f"(PE={res['pe_array_w']:.3f} W), Signals={res['signals_w']:.3f} W, "
          f"SliceLogic={res['slice_logic_w']:.3f} W, DSPs={res['dsps_w']:.3f} W, "
          f"Clocks={res['clocks_w']:.3f} W, match={res['match_pct']}%", flush=True)
    return res


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--samples', type=Path, default=REPO_ROOT / 'pi05_phaseq_gemm_samples.zip')
    parser.add_argument('--baseline-dcp', type=Path,
                        default=REPO_ROOT / 'build/registered-snapshot-10x256-af5acbf/v2_resident_registered_routed.dcp')
    parser.add_argument('--out', type=Path, default=REPO_ROOT / 'outputs/2026-12-05_power_row-zero-gating-10x256')
    parser.add_argument('--gbps', type=int, default=16)
    args = parser.parse_args()

    vivado_root = Path(os.environ['XILINX_VIVADO']).resolve(strict=True)
    vivado_bin = vivado_root / 'bin/vivado'
    baseline_dcp = args.baseline_dcp.resolve(strict=True)
    samples_zip = args.samples.resolve(strict=True)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    ev_root = EXP_DIR / 'evidence'
    ev_root.mkdir(parents=True, exist_ok=True)

    # Stage 0: Audit baseline CR & DSP CE gating
    base_audit = ev_root / 'baseline_af5acbf_cr_audit.txt'
    if not base_audit.is_file():
        print('[0/4] Auditing baseline_af5acbf clock regions & DSP CE pins...', flush=True)
        command([vivado_bin, '-mode', 'batch', '-nojournal', '-nolog',
                 '-source', SCRIPT_DIR / 'audit_clock_regions.tcl',
                 '-tclargs', baseline_dcp, base_audit],
                out, out / 'baseline_cr_audit.log')

    # Stage 1: Common synth + opt_design with V2_ROW_ZERO_GATE
    opt_dir = out / 'common_rzg_opt'
    opt_dcp = opt_dir / 'v2_resident_registered_opt.dcp'
    if not opt_dcp.is_file():
        print('[1/4] Running shared synth_design + opt_design (+define+V2_ROW_ZERO_GATE)...', flush=True)
        opt_dir.mkdir(parents=True, exist_ok=True)
        command([vivado_bin, '-mode', 'batch', '-nojournal',
                 '-log', opt_dir / 'vivado.log',
                 '-source', SCRIPT_DIR / 'rzg_impl.tcl',
                 '-tclargs', 'synth_opt', opt_dir],
                opt_dir, opt_dir / 'stdout.log')
    else:
        print(f'[1/4] Reusing existing {opt_dcp}', flush=True)

    # Stage 2: Parallel place_route for rzg_unconstrained and rzg_pblock_6cr
    print('[2/4] Running parallel 200 MHz place & route for rzg_unconstrained and rzg_pblock_6cr...', flush=True)

    def run_arm_route(arm: str) -> tuple[str, Path]:
        arm_dir = out / 'route' / arm
        routed_dcp = arm_dir / 'v2_resident_registered_routed.dcp'
        if not routed_dcp.is_file():
            arm_dir.mkdir(parents=True, exist_ok=True)
            command([vivado_bin, '-mode', 'batch', '-nojournal',
                     '-log', arm_dir / 'vivado.log',
                     '-source', SCRIPT_DIR / 'rzg_impl.tcl',
                     '-tclargs', 'place_route', arm, opt_dcp, arm_dir],
                    arm_dir, arm_dir / 'stdout.log')
        audit_out = arm_dir / 'cr_audit.txt'
        if not audit_out.is_file():
            command([vivado_bin, '-mode', 'batch', '-nojournal', '-nolog',
                     '-source', SCRIPT_DIR / 'audit_clock_regions.tcl',
                     '-tclargs', routed_dcp, audit_out],
                    arm_dir, arm_dir / 'cr_audit.log')
        stage = (arm_dir / 'stage.txt').read_text().strip()
        print(f'[ROUTE DONE] {arm}: stage={stage}', flush=True)
        return arm, routed_dcp

    routed_dcps = {'baseline_af5acbf': baseline_dcp}
    with ThreadPoolExecutor(max_workers=2) as ex:
        futs = [ex.submit(run_arm_route, arm) for arm in RZG_ARMS]
        for fut in as_completed(futs):
            arm, dcp_p = fut.result()
            routed_dcps[arm] = dcp_p

    # Stage 3: Prepare 3 real-captured pi0.5 benchmarks & compile post-route gate netlists
    print('[3/4] Preparing 3 real-captured pi0.5 benchmarks & compiling gate netlists...', flush=True)
    benchmarks = prepare_three_benchmarks(samples_zip, out, args.gbps)

    shm_base = Path('/dev/shm') if Path('/dev/shm').is_dir() else Path('/tmp')
    shm_root = Path(tempfile.mkdtemp(prefix='chipds_rzg_saif_', dir=shm_base))
    vivado_sem = threading.Semaphore(3)
    all_arms = ('baseline_af5acbf', *RZG_ARMS)
    try:
        gate_exes = {}
        with ThreadPoolExecutor(max_workers=3) as ex:
            futs = {ex.submit(compile_single_dcp_gate, arm, routed_dcps[arm], out, vivado_root, shm_root): arm
                    for arm in all_arms}
            for fut in as_completed(futs):
                arm = futs[fut]
                gate_exes[arm] = fut.result()
                print(f'[GATE COMPILED] {arm}', flush=True)

        print('[4/4] Running 3 arms x 3 benchmarks = 9 full-SAIF gate power jobs...', flush=True)
        power_results = {}
        with ThreadPoolExecutor(max_workers=4) as ex:
            futs = {}
            for arm in all_arms:
                for bname in BENCH_ORDER:
                    dest = out / 'power' / arm / bname
                    fut = ex.submit(eval_arm_case_power, arm, bname, benchmarks[bname], gate_exes[arm],
                                    routed_dcps[arm], dest, vivado_bin, shm_root, vivado_sem)
                    futs[fut] = (arm, bname)
            for fut in as_completed(futs):
                arm, bname = futs[fut]
                power_results[(arm, bname)] = fut.result()
    finally:
        shutil.rmtree(shm_root, ignore_errors=True)

    # Assemble evidence & summary tables
    arm_meta = {}
    base_dir = baseline_dcp.parent
    with (base_dir / 'summary.csv').open() as f:
        b_sum = next(csv.DictReader(f))
    b_lut, b_ff = parse_util_luts_ffs(base_dir / 'routed_util.rpt')
    arm_meta['baseline_af5acbf'] = dict(
        stage='complete',
        wns_ns=float(b_sum['wns_ns']),
        whs_ns=float(b_sum['whs_ns']),
        setup_failing=int(b_sum['setup_failing']),
        hold_failing=int(b_sum['hold_failing']),
        route_errors=int(b_sum['route_errors']),
        top_lut=b_lut,
        top_ff=b_ff,
        **parse_cr_audit(base_audit),
    )

    for arm in RZG_ARMS:
        arm_dir = out / 'route' / arm
        with (arm_dir / 'summary.csv').open() as f:
            s_row = next(csv.DictReader(f))
        a_lut, a_ff = parse_util_luts_ffs(arm_dir / 'routed_util.rpt')
        arm_meta[arm] = dict(
            stage=(arm_dir / 'stage.txt').read_text().strip(),
            wns_ns=float(s_row['wns_ns']),
            whs_ns=float(s_row['whs_ns']),
            setup_failing=int(s_row['setup_failing']),
            hold_failing=int(s_row['hold_failing']),
            route_errors=int(s_row['route_errors']),
            top_lut=a_lut,
            top_ff=a_ff,
            **parse_cr_audit(arm_dir / 'cr_audit.txt'),
        )
        ev_arm = ev_root / arm / 'route'
        ev_arm.mkdir(parents=True, exist_ok=True)
        for fname in ('stage.txt', 'summary.csv', 'pblock_binding_audit.txt', 'cr_audit.txt',
                      'route_status.rpt', 'routed_util.rpt', 'routed_timing.rpt',
                      'routed_setup_internal.rpt', 'routed_hold_internal.rpt',
                      'routed_fanout.rpt', 'snapshot_setup_to_bank.rpt', 'snapshot_setup_from_bank.rpt'):
            src_f = arm_dir / fname
            if src_f.is_file():
                shutil.copy2(src_f, ev_arm / fname)

    rows = []
    for bname in BENCH_ORDER:
        base_pwr = power_results[('baseline_af5acbf', bname)]
        for arm in all_arms:
            p = power_results[(arm, bname)]
            m = arm_meta[arm]
            ev_pwr = ev_root / arm / 'power' / bname
            ev_pwr.mkdir(parents=True, exist_ok=True)
            for fname in ('power.rpt', 'device_power.rpt', 'summary.json', 'metrics.txt'):
                shutil.copy2(out / 'power' / arm / bname / fname, ev_pwr / fname)

            rows.append(dict(
                benchmark=bname,
                arm=arm,
                timing_closed=(m['stage'] == 'complete'),
                wns_ns=m['wns_ns'],
                whs_ns=m['whs_ns'],
                setup_failing=m['setup_failing'],
                hold_failing=m['hold_failing'],
                active_cr_udut=m['active_cr_udut'],
                pe_dsp_gated=m['pe_dsp_gated'],
                top_lut=m['top_lut'],
                top_ff=m['top_ff'],
                cycles=p['cycles'],
                saif_match_pct=p['match_pct'],
                u_dut_dynamic_w=p['u_dut_dynamic_w'],
                u_dut_saving_w=base_pwr['u_dut_dynamic_w'] - p['u_dut_dynamic_w'],
                u_dut_saving_pct=100.0 * (1.0 - p['u_dut_dynamic_w'] / base_pwr['u_dut_dynamic_w']),
                pe_array_w=p['pe_array_w'],
                pe_array_saving_w=base_pwr['pe_array_w'] - p['pe_array_w'],
                total_on_chip_w=p['total_on_chip_w'],
                total_saving_pct=100.0 * (1.0 - p['total_on_chip_w'] / base_pwr['total_on_chip_w']),
                signals_w=p['signals_w'],
                signals_saving_w=base_pwr['signals_w'] - p['signals_w'],
                slice_logic_w=p['slice_logic_w'],
                slice_logic_saving_w=base_pwr['slice_logic_w'] - p['slice_logic_w'],
                dsps_w=p['dsps_w'],
                dsps_saving_w=base_pwr['dsps_w'] - p['dsps_w'],
                clocks_w=p['clocks_w'],
                clocks_saving_w=base_pwr['clocks_w'] - p['clocks_w'],
                bram_w=p['bram_w'],
                static_w=p['static_w'],
                core_energy_uj=p['core_dynamic_energy_uj'],
            ))

    save_csv(ev_root / 'ab_comparison.csv', rows)
    write_json(ev_root / 'ab_summary.json', dict(arm_meta=arm_meta, rows=rows))
    print('\n=== SUMMARY TABLE (200 MHz V2_ROW_ZERO_GATE Full-SAIF Gate Power) ===', flush=True)
    hdr = (f"{'benchmark':<15} {'arm':<20} {'closed':<6} {'WNS':>7} {'CR':>3} "
           f"{'u_dut(W)':>9} {'save(W)':>8} {'save(%)':>8} "
           f"{'PE(W)':>6} {'Sig(W)':>7} {'Logic(W)':>8} {'DSP(W)':>7} {'Clk(W)':>7}")
    print(hdr, flush=True)
    print('-' * len(hdr), flush=True)
    for r in rows:
        print(f"{r['benchmark']:<15} {r['arm']:<20} {str(r['timing_closed']):<6} "
              f"{r['wns_ns']:>+7.3f} {str(r['active_cr_udut']):>3} "
              f"{r['u_dut_dynamic_w']:>9.3f} {-r['u_dut_saving_w']:>+8.3f} {r['u_dut_saving_pct']:>+7.2f}% "
              f"{r['pe_array_w']:>6.3f} {r['signals_w']:>7.3f} {r['slice_logic_w']:>8.3f} "
              f"{r['dsps_w']:>7.3f} {r['clocks_w']:>7.3f}", flush=True)
    print('=== V2_ROW_ZERO_GATE EXPERIMENT COMPLETED SUCCESSFULLY ===', flush=True)


if __name__ == '__main__':
    main()
