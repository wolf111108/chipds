"""Reusable post-route VCS SAIF + Vivado report_power + two-prefix differential energy engine."""
from __future__ import annotations

import json
import os
import re
import shutil
import tempfile
import threading
from pathlib import Path

import numpy as np

from component_power import INSTANCES
from fixture import wire_registered_netlist, write_adapter
from replay_lib import CLOCK_PERIOD_NS, SOFT16_DIR, atomic_json, command, plusargs
from run import matrix

COMPONENT_ORDER = (
    'PE array',
    'IA buffer',
    'Weight buffer',
    'Sparse frontend and operand control',
    'Dequantizers',
    'Output drain and FIFO',
    'Control, clocks and other residual',
    'Core dynamic total',
)


def parse_components(report_text: str, total_w: float) -> dict[str, float]:
    """Extract disjoint functional component watts from Vivado report_power -hier."""
    found = {key: [] for key in INSTANCES}
    for line in report_text.splitlines():
        fields = [field.strip() for field in line.strip().strip('|').split('|')]
        if len(fields) != 2:
            continue
        label = fields[0].split(' (')[0].strip()
        for key, (instance, _) in INSTANCES.items():
            if re.search(r'(?:^|[./\s])' + instance + '$', label):
                val = fields[1]
                if re.fullmatch(r'\d+(?:\.\d+)?', val):
                    found[key].append(float(val))
                elif val == '<0.001':
                    found[key].append(0.0)
                else:
                    found[key].append(None)
    value = {}
    leaf_arrays = {'ia', 'weight', 'dequant'}
    for key, values in found.items():
        expected = INSTANCES[key][1]
        if None in values or len(values) > expected or (key not in leaf_arrays and len(values) != expected):
            raise ValueError(f'hierarchy {key}: matched {len(values)}/{expected} rows in power.rpt')
        value[key] = sum(values)

    def residual(parent_w, parent_rows, children):
        raw = parent_w - sum(value[c] for c in children)
        child_rows = sum(INSTANCES[c][1] for c in children)
        tol = 0.001 * (child_rows + parent_rows) + 1e-9
        if raw < -tol:
            raise ValueError(f'negative hierarchy residual {raw:.6f} W (< -{tol:.6f} W) for {children}')
        return max(0.0, raw)

    raw_groups = {
        'PE array': value['pe'],
        'IA buffer': value['ia'],
        'Weight buffer': value['weight'],
        'Sparse frontend and operand control': residual(value['front'], 1, ('ia', 'weight')),
        'Dequantizers': value['dequant'],
        'Output drain and FIFO': residual(value['drain'], 1, ('dequant',)),
        'Control, clocks and other residual': residual(total_w, 1, ('pe', 'front', 'drain')),
    }
    raw_sum = sum(raw_groups.values())
    scale = (total_w / raw_sum) if raw_sum > 0 else 1.0
    groups = {k: v * scale for k, v in raw_groups.items()}
    groups['Core dynamic total'] = total_w
    return groups


def reconstruct_differential(full_cycles: int, short_obs: dict, long_obs: dict) -> dict:
    """Exact Head+Interior+Tail energy from N_short (head+tail) and N_long (head+interior+tail)."""
    c_short, c_long = short_obs['cycles'], long_obs['cycles']
    if not (0 < c_short < c_long <= full_cycles):
        raise ValueError(f'invalid cycle ordering: short={c_short}, long={c_long}, full={full_cycles}')
    t_short_us = c_short * CLOCK_PERIOD_NS / 1000.0
    t_long_us = c_long * CLOCK_PERIOD_NS / 1000.0
    t_full_us = full_cycles * CLOCK_PERIOD_NS / 1000.0
    dt_us = t_long_us - t_short_us

    def interp_energy_uj(w_short, w_long):
        e_short = w_short * t_short_us
        e_long = w_long * t_long_us
        p_interior = (e_long - e_short) / dt_us
        if p_interior <= 0:
            raise ValueError(f'non-positive steady-state interior power {p_interior}')
        e_full = e_short + p_interior * (t_full_us - t_short_us)
        return e_full, e_full / t_full_us, p_interior

    e_core_uj, w_core, w_interior = interp_energy_uj(
        short_obs['u_dut_dynamic_w'], long_obs['u_dut_dynamic_w'])
    e_dev_dyn_uj, w_dev_dyn, _ = interp_energy_uj(
        short_obs['device_dynamic_w'], long_obs['device_dynamic_w'])
    w_static = (short_obs['device_static_w'] * t_short_us +
                ((long_obs['device_static_w'] * t_long_us - short_obs['device_static_w'] * t_short_us) / dt_us) *
                (t_full_us - t_short_us)) / t_full_us

    comp_w = {}
    comp_uj = {}
    for name in COMPONENT_ORDER:
        if name == 'Core dynamic total':
            comp_w[name] = w_core
            comp_uj[name] = e_core_uj
            continue
        e_s = short_obs['components_w'][name] * t_short_us
        e_l = long_obs['components_w'][name] * t_long_us
        p_int = max(0.0, (e_l - e_s) / dt_us)
        e_f = e_s + p_int * (t_full_us - t_short_us)
        comp_uj[name] = e_f
        comp_w[name] = e_f / t_full_us

    part_sum = sum(comp_uj[k] for k in COMPONENT_ORDER if k != 'Core dynamic total')
    if part_sum > 0:
        factor = e_core_uj / part_sum
        for k in COMPONENT_ORDER:
            if k != 'Core dynamic total':
                comp_uj[k] *= factor
                comp_w[k] = comp_uj[k] / t_full_us

    return dict(
        u_dut_dynamic_w=w_core,
        steady_interior_dynamic_w=w_interior,
        core_dynamic_energy_uj=e_core_uj,
        device_dynamic_w=w_dev_dyn,
        device_static_w=w_static,
        total_on_chip_w=w_dev_dyn + w_static,
        total_on_chip_energy_uj=(w_dev_dyn + w_static) * t_full_us,
        match_pct=min(short_obs['match_pct'], long_obs['match_pct']),
        matched_nets=min(short_obs['matched_nets'], long_obs['matched_nets']),
        total_nets=long_obs['total_nets'],
        confidence=long_obs['confidence'],
        components_w=comp_w,
        components_uj=comp_uj,
    )


def slice_pair_tiles(tiles: int, reuse: int):
    """Choose (N_short, N_long) preserving both w_group<2 startup and w_group==w_groups tail."""
    if reuse == 1:
        if tiles < 12 or tiles % 2 != 0:
            return None
        return 4, 12
    w_groups = tiles // reuse
    if w_groups < 4:
        return None
    return 2 * reuse, 4 * reuse


def prefix_issues(act_mem: Path, k: int, sub_tiles: int, skip: int, p: int = 10) -> int:
    if not skip:
        return 4 * k * sub_tiles
    total = 0
    with Path(act_mem).open() as af:
        for _ in range(sub_tiles):
            a = matrix(af, k, p, 8)
            magnitude = np.where(a < 0, ~a, a)
            for g in range(4):
                digits = ((magnitude >> (2 * g)) & 3) + ((a < 0) & (g == 0))
                total += int(np.any(digits != 0, axis=1).sum())
    return total


def compile_gate_pair(out: Path, serial_dcp: Path | None, snapshot_dcp: Path, vivado_root: Path, shm_root: Path,
                      *, p: int = 10, c: int = 256, lanes: int = 64) -> dict[bool, Path]:
    """Export post-route funcsim netlists from serial & snapshot DCPs and compile VCS gate executables."""
    gate_dir = Path(out) / 'compile_gate'
    gate_dir.mkdir(parents=True, exist_ok=True)
    vivado = vivado_root / 'bin/vivado'
    glbl = vivado_root / 'data/verilog/src/glbl.v'
    unisims = vivado_root / 'data/verilog/src/unisims'
    unimacro = vivado_root / 'data/verilog/src/unimacro'
    retarget = vivado_root / 'data/verilog/src/retarget'
    exes = {}
    for snapshot, dcp in [(False, serial_dcp), (True, snapshot_dcp)]:
        if dcp is None:
            continue
        tag = 'snapshot' if snapshot else 'serial'
        work = gate_dir / tag
        work.mkdir(exist_ok=True)
        exe = work / 'simv_gate'
        if not (work / 'compiled.ok').is_file():
            scratch = shm_root / f'export_{tag}'
            scratch.mkdir(parents=True, exist_ok=True)
            try:
                command([vivado, '-mode', 'batch', '-nojournal', '-nolog',
                         '-source', SOFT16_DIR / 'registered_power.tcl',
                         '-tclargs', 'export_any', dcp, scratch],
                        work, work / 'export.log')
                for rpt in ('route_status.rpt', 'timing.rpt'):
                    shutil.copy2(scratch / rpt, work / rpt)
                write_adapter(scratch / 'core.v', work / 'fixture.svh', ia_window=True, runtime_k=True)
                wire_registered_netlist(scratch / 'core.v', scratch / 'bound.v', ia_window=True)
                defines = ['BW_REGISTERED_FIXTURE', 'BW_NETLIST', 'BW_IA_WINDOW',
                           f'BW_P={p}', f'BW_C={c}', 'BW_K=768', f'SOFT_LANES={lanes}']
                if snapshot:
                    defines.append('V2_ACC_SNAPSHOT')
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
        exes[snapshot] = exe
    return exes


def run_single_gate_power(task: dict, gate_exes: dict, dcps: dict, vivado_bin: Path,
                          shm_root: Path, vivado_sem: threading.Semaphore) -> dict:
    """Run one VCS gate-level SAIF capture + Vivado report_power job with resume support."""
    dest: Path = task['dest']
    done_file = dest / 'done.json'
    if done_file.is_file():
        return json.loads(done_file.read_text())
    dest.mkdir(parents=True, exist_ok=True)
    saif_bytes = None
    if not ((dest / 'power.rpt').is_file() and (dest / 'summary.json').is_file()):
        snapshot = task['snapshot']
        exe = gate_exes[snapshot]
        dcp = dcps[snapshot]
        vec_dir: Path = task['vec_dir']
        reuse = task['reuse']
        scratch = Path(tempfile.mkdtemp(prefix=f"saif_{task['id']}_", dir=shm_root))
        saif_path = scratch / 'core.saif'
        sub_env = dict(os.environ, TMPDIR=str(scratch))
        try:
            for name in ('act.mem', 'weight.mem', 'plane.mem'):
                stream = 'resident_w.mem' if name == 'weight.mem' and reuse > 1 else name
                (scratch / name).symlink_to((vec_dir / stream).resolve())
            args = [exe, '+vcs+lic+wait', *plusargs(task['tiles'], task['skip'], task['issues'], task['rate']),
                    f"+k={task['k']}", f"+reuse_tiles={reuse}", f"+saif_out={saif_path}"]
            command(args, scratch, dest / 'gate_sim.log', env=sub_env)
            gate_log = (dest / 'gate_sim.log').read_text()
            if 'BW_PASS' not in gate_log.splitlines() or not saif_path.is_file() or saif_path.stat().st_size == 0:
                raise ValueError(f'Gate simulation or SAIF missing in {dest}')
            gate_metrics = (scratch / 'metrics.txt').read_text().strip()
            if gate_metrics != task['rtl_metrics_raw']:
                raise ValueError(f"Gate/RTL metrics mismatch in {dest}: {gate_metrics} != {task['rtl_metrics_raw']}")
            shutil.copy2(scratch / 'metrics.txt', dest / 'metrics.txt')
            saif_bytes = saif_path.stat().st_size
            with vivado_sem:
                command([vivado_bin, '-mode', 'batch', '-nojournal',
                         '-log', dest / 'vivado_power.log',
                         '-source', SOFT16_DIR / 'registered_power.tcl',
                         '-tclargs', 'report_saif', dcp, saif_path, dest],
                        scratch, dest / 'report_stdout.log', env=sub_env)
        finally:
            shutil.rmtree(scratch, ignore_errors=True)

    summary = json.loads((dest / 'summary.json').read_text())
    report_text = (dest / 'power.rpt').read_text()
    comps_w = parse_components(report_text, summary['u_dut_dynamic_w'])
    t_us = task['cycles'] * CLOCK_PERIOD_NS / 1000.0
    comps_uj = {k: v * t_us for k, v in comps_w.items()}
    result = dict(
        id=task['id'],
        tiles=task['tiles'],
        cycles=task['cycles'],
        duration_us=t_us,
        saif_bytes=saif_bytes,
        **summary,
        core_dynamic_energy_uj=summary['u_dut_dynamic_w'] * t_us,
        total_on_chip_energy_uj=summary['total_on_chip_w'] * t_us,
        components_w=comps_w,
        components_uj=comps_uj,
    )
    atomic_json(done_file, result)
    print(f"[DONE] {task['id']}: {task['cycles']} cyc, u_dut={result['u_dut_dynamic_w']:.3f} W, "
          f"match={result['match_pct']}%, E={result['core_dynamic_energy_uj']:.3f} uJ", flush=True)
    return result
