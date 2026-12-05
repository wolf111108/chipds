#!/usr/bin/env python3
"""Run controlled Pblock co-location 200 MHz route + gate-level SAIF power A/B comparison."""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import csv
import json
import os
import re
import shutil
import subprocess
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
                        compile_rtl_pair, digest, plusargs, run_rtl_trace,
                        save_csv, write_json)
from saif_power_lib import COMPONENT_ORDER, parse_components
from vectors import LANES, LINEAR_GROUPS, fused_entry, load_capture, pack_skip_rates, prepare, read_manifest

ROWS, COLS, HEADS = 10, 256, 8
ARMS = (
    'arm1_pblock_8grp_cr',
    'arm2_pblock_6cr_compact',
    'arm3_pblock_8grp_cr_pwropt',
    'arm4_pblock_6cr_compact_pwropt',
)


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


def parse_grid_audit(audit_path: Path) -> dict:
    text = audit_path.read_text()
    m_cr = re.search(r'ACTIVE_CLOCK_REGIONS:\s*total_design=(\d+)\s*/\s*20,\s*u_dut=(\d+)\s*/\s*20', text)
    m_ab = re.search(r'PE ACC_A\(partial_q\[0\]\)->ACC_B\(drain_q\[0\]\)\s*:\s*N=\s*\d+.*?p50=\s*(\d+).*?max=\s*(\d+)\s+mean=([0-9.]+)', text)
    m_dd = re.search(r'Drain sum_q\[0\] -> u_dequant \(Slice dist\)\s*:\s*N=\s*\d+.*?p50=\s*(\d+).*?max=\s*(\d+)\s+mean=([0-9.]+)', text)
    m_wc = re.search(r'Weight_BRAM\[g\] -> PE_Cluster\[g\] \(CR hops\)\s*:\s*N=\s*\d+.*?p50=\s*(\d+).*?max=\s*(\d+)\s+mean=([0-9.]+)', text)
    return dict(
        active_cr_total=int(m_cr[1]) if m_cr else None,
        active_cr_udut=int(m_cr[2]) if m_cr else None,
        ab_slice_p50=int(m_ab[1]) if m_ab else None,
        ab_slice_max=int(m_ab[2]) if m_ab else None,
        ab_slice_mean=float(m_ab[3]) if m_ab else None,
        drain_deq_slice_p50=int(m_dd[1]) if m_dd else None,
        drain_deq_slice_max=int(m_dd[2]) if m_dd else None,
        drain_deq_slice_mean=float(m_dd[3]) if m_dd else None,
        wbram_pe_cr_hops_p50=int(m_wc[1]) if m_wc else None,
        wbram_pe_cr_hops_max=int(m_wc[2]) if m_wc else None,
        wbram_pe_cr_hops_mean=float(m_wc[3]) if m_wc else None,
    )


def parse_util_luts_ffs(util_path: Path) -> tuple[int, int]:
    text = util_path.read_text()
    m_lut = re.search(r'\|\s*Slice LUTs\s*\|\s*(\d+)\s*\|', text)
    m_ff = re.search(r'\|\s*Slice Registers\s*\|\s*(\d+)\s*\|', text)
    return (int(m_lut[1]) if m_lut else 0), (int(m_ff[1]) if m_ff else 0)


def prepare_two_benchmarks(samples_zip: Path, work_dir: Path, rate: int) -> dict[str, dict]:
    """Prepare full-SAIF vectors + golden RTL metrics for qkv_proj(K=256) and pv(K=768, KV4)."""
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

    # 1. qkv_proj (W4 linear, K=1024 -> K=768 + K=256; we use K=256 50 tiles = 17,484 cycles)
    qkv_sources = [records[op] for op in LINEAR_GROUPS['qkv_proj']]
    qkv_entry = fused_entry('qkv_proj', qkv_sources, p=ROWS)
    qkv_vec_root = bench_dir / 'vectors/qkv_proj'
    if qkv_vec_root.exists():
        shutil.rmtree(qkv_vec_root)
    qkv_groups = prepare(src, qkv_vec_root, qkv_entry, paired=False, members=qkv_sources, p=ROWS, c=COLS)
    qkv_g256 = next(g for g in qkv_groups if g['k'] == 256)

    # 2. pv (KV-INT4 Scheme A, 8-head MQA M=400, K=1018 -> K=768 80 tiles = 14,193 cycles)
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

    rtl_exes = compile_rtl_pair(bench_dir, p=ROWS, c=COLS, lanes=LANES)
    snap_exe = rtl_exes[True]

    qkv_rtl = run_rtl_trace(
        snap_exe, qkv_vec_root / 'k256', bench_dir / 'rtl/qkv_proj_k256',
        qkv_g256['tiles'], 1, qkv_g256['skip_issues'], rate, 256, qkv_g256['reuse_tiles'])
    pv_rtl = run_rtl_trace(
        snap_exe, pv_vec_root / 'k768', bench_dir / 'rtl/pv_kv4_k768',
        pv_g768['tiles'], 1, pv_g768['skip_issues'], rate, 768, pv_g768['reuse_tiles'])

    meta = {
        'qkv_proj_k256': dict(
            vec_dir=str((qkv_vec_root / 'k256').resolve()),
            k=256, tiles=qkv_g256['tiles'], reuse=qkv_g256['reuse_tiles'],
            issues=qkv_g256['skip_issues'], rate=rate,
            cycles=qkv_rtl['cycles'], rtl_metrics_raw=qkv_rtl['metrics_raw'],
        ),
        'pv_kv4_k768': dict(
            vec_dir=str((pv_vec_root / 'k768').resolve()),
            k=768, tiles=pv_g768['tiles'], reuse=pv_g768['reuse_tiles'],
            issues=pv_g768['skip_issues'], rate=rate,
            cycles=pv_rtl['cycles'], rtl_metrics_raw=pv_rtl['metrics_raw'],
        ),
    }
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
    scratch = Path(tempfile.mkdtemp(prefix=f'exp_{arm_name}_', dir=shm_root))
    try:
        # Use export_any only when WNS>=0 & WHS>=0; if an arm missed timing slightly, export funcsim directly for diagnostic power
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


def eval_arm_case_power(arm_name: str, case_name: str, case_cfg: dict, gate_exe: Path | None, dcp: Path,
                        dest: Path, vivado_bin: Path, shm_root: Path | None,
                        vivado_sem: threading.Semaphore | None, *, postprocess_only: bool = False) -> dict:
    done_json = dest / 'done.json'
    if done_json.is_file():
        cached = json.loads(done_json.read_text())
        if 'signals_w' in cached:
            return cached
    if not ((dest / 'device_power.rpt').is_file() and (dest / 'power.rpt').is_file() and (dest / 'summary.json').is_file()):
        if postprocess_only:
            raise RuntimeError(f'Missing completed SAIF power reports in {dest}')
        dest.mkdir(parents=True, exist_ok=True)
        assert gate_exe is not None and shm_root is not None and vivado_sem is not None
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
        drain_fifo_w=hier_comps['Output drain and FIFO'],
        dequant_w=hier_comps['Dequantizers'],
    )
    atomic_json(done_json, res)
    print(f"[POWER DONE] {arm_name} / {case_name}: u_dut={res['u_dut_dynamic_w']:.3f} W, "
          f"Signals={res['signals_w']:.3f} W, Clocks={res['clocks_w']:.3f} W, "
          f"BRAM={res['bram_w']:.3f} W, match={res['match_pct']}%", flush=True)
    return res


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--samples', type=Path, default=REPO_ROOT / 'pi05_phaseq_gemm_samples.zip')
    parser.add_argument('--baseline-dcp', type=Path,
                        default=REPO_ROOT / 'build/registered-snapshot-10x256-af5acbf/v2_resident_registered_routed.dcp')
    parser.add_argument('--out', type=Path, default=REPO_ROOT / 'outputs/2026-12-05_power_pblock-colocation-10x256')
    parser.add_argument('--gbps', type=int, default=16)
    parser.add_argument('--postprocess-only', action='store_true',
                        help='Aggregate existing route + SAIF power outputs into evidence/ without launching EDA tools.')
    args = parser.parse_args()

    baseline_dcp = args.baseline_dcp.resolve(strict=True)
    samples_zip = args.samples.resolve(strict=True)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    ev_root = EXP_DIR / 'evidence'
    ev_root.mkdir(parents=True, exist_ok=True)
    base_audit = ev_root / 'baseline_af5acbf_grid_audit.txt'

    failed_arms: dict[str, str] = {}
    power_failed_arms: dict[str, str] = {}

    if args.postprocess_only:
        vivado_bin = Path('/bin/false')
        routed_dcps = {'baseline_af5acbf': baseline_dcp}
        for arm in ARMS:
            dcp_p = out / 'route' / arm / 'v2_resident_registered_routed.dcp'
            if dcp_p.is_file():
                routed_dcps[arm] = dcp_p
            else:
                failed_arms[arm] = 'missing routed.dcp'
        benchmarks = json.loads((out / 'benchmarks/benchmarks.json').read_text())
        routed_arms = tuple(arm for arm in ('baseline_af5acbf', *ARMS) if arm in routed_dcps)
        power_results = {}
        for arm in routed_arms:
            for bname, bcfg in benchmarks.items():
                dest = out / 'power' / arm / bname
                try:
                    power_results[(arm, bname)] = eval_arm_case_power(
                        arm, bname, bcfg, None, routed_dcps[arm], dest, vivado_bin, None, None, postprocess_only=True)
                except Exception as exc:
                    glog = (dest / 'gate_sim.log').read_text().strip() if (dest / 'gate_sim.log').is_file() else str(exc)
                    power_failed_arms[arm] = glog.splitlines()[3] if len(glog.splitlines()) >= 4 else str(exc)
    else:
        vivado_root = Path(os.environ['XILINX_VIVADO']).resolve(strict=True)
        vivado_bin = vivado_root / 'bin/vivado'

        # Refresh baseline grid audit with all 3 distance metrics
        print('[0/4] Running full 3-metric grid audit on baseline_af5acbf...', flush=True)
        command([vivado_bin, '-mode', 'batch', '-nojournal', '-nolog',
                 '-source', SCRIPT_DIR / 'query_fpga_grid.tcl',
                 '-tclargs', baseline_dcp, base_audit],
                out, out / 'baseline_grid_audit.log')

        # Stage 1: Common synth + opt_design
        opt_dir = out / 'common_opt'
        opt_dcp = opt_dir / 'v2_resident_registered_opt.dcp'
        if not opt_dcp.is_file():
            print('[1/4] Running shared synth_design + opt_design...', flush=True)
            opt_dir.mkdir(parents=True, exist_ok=True)
            command([vivado_bin, '-mode', 'batch', '-nojournal',
                     '-log', opt_dir / 'vivado.log',
                     '-source', SCRIPT_DIR / 'pblock_impl.tcl',
                     '-tclargs', 'synth_opt', opt_dir],
                    opt_dir, opt_dir / 'stdout.log')
        else:
            print(f'[1/4] Reusing existing {opt_dcp}', flush=True)

        # Stage 2: Parallel place_route for Pblock arms + grid audits
        print(f'[2/4] Running parallel place & route for {len(ARMS)} Pblock arms...', flush=True)

        def run_arm_route(arm: str) -> tuple[str, Path]:
            arm_dir = out / 'route' / arm
            routed_dcp = arm_dir / 'v2_resident_registered_routed.dcp'
            if not routed_dcp.is_file():
                arm_dir.mkdir(parents=True, exist_ok=True)
                command([vivado_bin, '-mode', 'batch', '-nojournal',
                         '-log', arm_dir / 'vivado.log',
                         '-source', SCRIPT_DIR / 'pblock_impl.tcl',
                         '-tclargs', 'place_route', arm, opt_dcp, arm_dir],
                        arm_dir, arm_dir / 'stdout.log')
            audit_out = arm_dir / 'grid_audit.txt'
            if not audit_out.is_file():
                command([vivado_bin, '-mode', 'batch', '-nojournal', '-nolog',
                         '-source', SCRIPT_DIR / 'query_fpga_grid.tcl',
                         '-tclargs', routed_dcp, audit_out],
                        arm_dir, arm_dir / 'grid_audit.log')
            stage = (arm_dir / 'stage.txt').read_text().strip()
            print(f'[ROUTE DONE] {arm}: stage={stage}', flush=True)
            return arm, routed_dcp

        routed_dcps = {'baseline_af5acbf': baseline_dcp}
        with ThreadPoolExecutor(max_workers=3) as ex:
            futs = {ex.submit(run_arm_route, arm): arm for arm in ARMS}
            for fut in as_completed(futs):
                arm = futs[fut]
                try:
                    _, dcp_path = fut.result()
                    routed_dcps[arm] = dcp_path
                except Exception as exc:
                    arm_dir = out / 'route' / arm
                    stage = (arm_dir / 'stage.txt').read_text().strip() if (arm_dir / 'stage.txt').is_file() else 'failed'
                    failed_arms[arm] = f'{stage}: {exc}'
                    print(f'[ROUTE FAILED] {arm}: {failed_arms[arm]}', flush=True)

        # Stage 3: Prepare benchmark vectors & run gate-level SAIF + Vivado report_power
        print('[3/4] Preparing qkv_proj & pv benchmark vectors and compiling gate netlists...', flush=True)
        benchmarks = prepare_two_benchmarks(samples_zip, out, args.gbps)

        shm_base = Path('/dev/shm') if Path('/dev/shm').is_dir() else Path('/tmp')
        shm_root = Path(tempfile.mkdtemp(prefix='chipds_pblock_saif_', dir=shm_base))
        vivado_sem = threading.Semaphore(3)
        routed_arms = tuple(arm for arm in ('baseline_af5acbf', *ARMS) if arm in routed_dcps)
        try:
            gate_exes = {}
            with ThreadPoolExecutor(max_workers=2) as ex:
                futs = {ex.submit(compile_single_dcp_gate, arm, routed_dcps[arm], out, vivado_root, shm_root): arm
                        for arm in routed_arms}
                for fut in as_completed(futs):
                    arm = futs[fut]
                    gate_exes[arm] = fut.result()
                    print(f'[GATE COMPILED] {arm}', flush=True)

            print(f'[4/4] Running full gate-level SAIF + Vivado report_power across {len(routed_arms)} arms x 2 benchmarks...', flush=True)
            power_results = {}
            with ThreadPoolExecutor(max_workers=4) as ex:
                futs = {}
                for arm in routed_arms:
                    for bname, bcfg in benchmarks.items():
                        dest = out / 'power' / arm / bname
                        fut = ex.submit(eval_arm_case_power, arm, bname, bcfg, gate_exes[arm],
                                        routed_dcps[arm], dest, vivado_bin, shm_root, vivado_sem)
                        futs[fut] = (arm, bname)
                for fut in as_completed(futs):
                    arm, bname = futs[fut]
                    try:
                        power_results[(arm, bname)] = fut.result()
                    except Exception as exc:
                        power_failed_arms[arm] = str(exc)
                        print(f'[POWER FAILED] {arm} / {bname}: {exc}', flush=True)
        finally:
            shutil.rmtree(shm_root, ignore_errors=True)

    # Assemble physical + power A/B comparison CSV and archive compact reports into evidence/
    arm_meta = {}
    # Baseline metadata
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
        **parse_grid_audit(base_audit),
    )

    for arm in ARMS:
        arm_dir = out / 'route' / arm
        ev_arm = ev_root / arm / 'route'
        ev_arm.mkdir(parents=True, exist_ok=True)
        if arm in failed_arms:
            arm_meta[arm] = dict(stage=(arm_dir / 'stage.txt').read_text().strip() if (arm_dir / 'stage.txt').is_file() else 'failed',
                                 error=failed_arms[arm])
            for fname in ('stage.txt', 'pblock_binding_audit.txt', 'placed_util.rpt', 'placed_timing.rpt',
                          'placed_congestion.rpt', 'route_status.rpt', 'vivado.log'):
                src_f = arm_dir / fname
                if src_f.is_file():
                    shutil.copy2(src_f, ev_arm / fname)
            continue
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
            **parse_grid_audit(arm_dir / 'grid_audit.txt'),
        )
        # Copy compact route & STA evidence (summarize 14 MB pwropt.rpt instead of copying raw 104k lines)
        for fname in ('stage.txt', 'summary.csv', 'pblock_binding_audit.txt', 'grid_audit.txt',
                      'route_status.rpt', 'routed_util.rpt', 'routed_timing.rpt',
                      'routed_setup_internal.rpt', 'routed_hold_internal.rpt',
                      'snapshot_setup_to_bank.rpt', 'snapshot_setup_from_bank.rpt'):
            src_f = arm_dir / fname
            if src_f.is_file():
                shutil.copy2(src_f, ev_arm / fname)
        pwropt_src = arm_dir / 'pwropt.rpt'
        if pwropt_src.is_file():
            plines = pwropt_src.read_text().splitlines()
            tool_idx = next((i for i, l in enumerate(plines) if l.startswith('3.3.2 Tool Gated Slice Registers')), None)
            excerpt = plines[:60]
            if tool_idx is not None:
                excerpt += ['', '... [omitted 3.1.1 & 3.3.1 user-gated tables for size] ...', ''] + plines[tool_idx:tool_idx + 40]
            (ev_arm / 'pwropt_summary.rpt').write_text('\n'.join(excerpt) + '\n')
        if arm in power_failed_arms:
            arm_meta[arm]['gate_power_error'] = power_failed_arms[arm]
            for bname in benchmarks:
                gsrc = out / 'power' / arm / bname / 'gate_sim.log'
                if gsrc.is_file():
                    ev_pwr = ev_root / arm / 'power' / bname
                    ev_pwr.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(gsrc, ev_pwr / 'gate_sim.log')

    rows = []
    for bname in ('qkv_proj_k256', 'pv_kv4_k768'):
        base_pwr = power_results[('baseline_af5acbf', bname)]
        for arm in routed_arms:
            if (arm, bname) not in power_results:
                continue
            p = power_results[(arm, bname)]
            m = arm_meta[arm]
            # Copy compact power reports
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
                active_cr_total=m['active_cr_total'],
                active_cr_udut=m['active_cr_udut'],
                top_lut=m['top_lut'],
                top_ff=m['top_ff'],
                ab_slice_mean=m['ab_slice_mean'],
                drain_deq_slice_mean=m['drain_deq_slice_mean'],
                wbram_pe_cr_hops_mean=m['wbram_pe_cr_hops_mean'],
                cycles=p['cycles'],
                saif_match_pct=p['match_pct'],
                u_dut_dynamic_w=p['u_dut_dynamic_w'],
                u_dut_saving_w=base_pwr['u_dut_dynamic_w'] - p['u_dut_dynamic_w'],
                u_dut_saving_pct=100.0 * (1.0 - p['u_dut_dynamic_w'] / base_pwr['u_dut_dynamic_w']),
                total_on_chip_w=p['total_on_chip_w'],
                total_saving_pct=100.0 * (1.0 - p['total_on_chip_w'] / base_pwr['total_on_chip_w']),
                signals_w=p['signals_w'],
                signals_saving_w=base_pwr['signals_w'] - p['signals_w'],
                clocks_w=p['clocks_w'],
                clocks_saving_w=base_pwr['clocks_w'] - p['clocks_w'],
                bram_w=p['bram_w'],
                bram_saving_w=base_pwr['bram_w'] - p['bram_w'],
                slice_logic_w=p['slice_logic_w'],
                dsps_w=p['dsps_w'],
                static_w=p['static_w'],
                core_energy_uj=p['core_dynamic_energy_uj'],
            ))

    save_csv(ev_root / 'ab_comparison.csv', rows)
    write_json(ev_root / 'ab_summary.json', dict(arm_meta=arm_meta, rows=rows))
    print('\n=== SUMMARY TABLE (200 MHz Route + Full-SAIF Gate Power) ===', flush=True)
    header = (f"{'benchmark':<14} {'arm':<31} {'closed':<6} {'WNS':>7} {'CRs':>4} "
              f"{'u_dut(W)':>9} {'save(%)':>8} {'Sig(W)':>7} {'Clk(W)':>7} {'BRAM(W)':>8}")
    print(header, flush=True)
    print('-' * len(header), flush=True)
    for r in rows:
        print(f"{r['benchmark']:<14} {r['arm']:<31} {str(r['timing_closed']):<6} "
              f"{r['wns_ns']:>+7.3f} {str(r['active_cr_udut']):>4} "
              f"{r['u_dut_dynamic_w']:>9.3f} {r['u_dut_saving_pct']:>+7.2f}% "
              f"{r['signals_w']:>7.3f} {r['clocks_w']:>7.3f} {r['bram_w']:>8.3f}", flush=True)
    print('=== PBLOCK CO-LOCATION EXPERIMENT COMPLETED SUCCESSFULLY ===', flush=True)


if __name__ == '__main__':
    main()
