"""21-tile paired PV throughput and short-window power on the 200 MHz registered core."""
import argparse
import json
import math
import os
from pathlib import Path

import numpy as np

from fixture import wire_window_netlist, write_adapter
from measure import CLOCK_PERIOD_NS, command, compile_replay, digest, plusargs, save_csv
from phaseq_vectors import hex_rows, load_capture, rhs_passes, weight_rows
from run import ROOT, make_reference

HERE = Path(__file__).resolve().parent
M, K, N = 50, 227, 64
MATRICES, REUSE = 3, 7
TILES = MATRICES * REUSE
OPS = 2 * MATRICES * M * K * N
PROFILE = ROOT / 'v2/docs/evidence/phaseq_pv_paired_17e4a80/inputs_manifest.json'
FIELDS = 'tile cycle issues beats compute_cycles drain_cycles compute_drain load_only control ia_writes writes load_service_cycles drained'.split()
DEFAULT_WINDOWS = ('first_load', 'early_refill', 'early_resident')
# Indices into [start, first load, tile 1, ..., tile 21].
WINDOWS = {'first_load': (0, 1), 'early_refill': (1, 3), 'early_resident': (3, 6),
           'refill': (7, 10), 'resident': (10, 13), 'middle_group': (8, 15), 'full': (0, 22)}


def proxy_operands(rates, seed):
    rng = np.random.default_rng(seed)
    groups = REUSE * K
    rows = np.zeros((groups, 8), np.uint8)
    for plane, fraction in enumerate(rates):
        active = rng.permutation(groups)[:groups - round(groups * fraction)]
        digits = rng.integers(0, 4, (len(active), 8), dtype=np.uint8)
        tail = active >= (REUSE - 1) * K
        digits[tail, 2:] = 0
        witness = np.where(tail, rng.integers(2, size=len(active)), rng.integers(8, size=len(active)))
        digits[np.arange(len(active)), witness] = rng.integers(1, 4, len(active), dtype=np.uint8)
        rows[active] |= digits << (2 * plane)
    rhs = rng.integers(-128, 128, size=(K, N), dtype=np.int16).astype(np.int8)
    return rows, rhs


def capture_operands(source):
    manifest = json.loads((source/'manifest.json').read_text())
    entries = [e for e in manifest['operators'] if e['operator'] == 'pv']
    if manifest['component'] != 'expert' or len(entries) != 1:
        raise ValueError(f'Expected one Expert PV capture in {source}')
    pv = entries[0]
    if (pv['m'], pv['k'], pv['n']) != (M, K, N):
        raise ValueError(f'Expected {M}x{K}x{N} PV at {source}')
    a, b, bias, normal = load_capture(source, pv)
    np.testing.assert_array_equal(a.astype(np.int32) @ b.astype(np.int32) + bias, normal)
    padded = np.zeros((REUSE * 8, K), dtype=np.int8)
    padded[:M] = a
    return padded.reshape(REUSE, 8, K).transpose(0, 2, 1).reshape(REUSE*K, 8), b, pv['sha256']


def prepare_inputs(out, captures):
    if captures and len(captures) not in (1, MATRICES):
        raise ValueError('--captures takes one expert directory repeated three times, or three in replay order')
    sources = captures * MATRICES if captures and len(captures) == 1 else captures
    if not sources:
        profile = json.loads(PROFILE.read_text())
        rates = next(e['sample_lhs_skip'] for e in profile['operators'] if e['operator'] == 'pv')
    provenance = []
    with (out/'act.mem').open('w') as af, (out/'weight.mem').open('w') as wf, (out/'resident.mem').open('w') as rf:
        for i in range(MATRICES):
            if sources:
                rows, rhs, sha = capture_operands(sources[i])
                provenance.append(dict(source=str(sources[i].resolve()), pv_sha256=sha))
            else:
                rows, rhs = proxy_operands(rates, 423+i)
                provenance.append(dict(seed=423+i, pack_zero_rate=rates))
            paired = rhs_passes(rhs, 8, paired=True)[0][1]
            encoded = weight_rows(paired)
            af.write(hex_rows(rows))
            wf.write(encoded * REUSE)  # expanded reference stream
            rf.write(encoded)          # one physical W load per matrix
    issued = make_reference(out, K, TILES, lanes=64)
    if not sources and issued != MATRICES * sum(REUSE*K - round(REUSE*K*f) for f in rates):
        raise ValueError('Proxy issue count differs from captured per-plane rates')
    return issued, provenance


def window_table(points):
    table = {}
    for name, (begin, end) in WINDOWS.items():
        first, last = points[begin], points[end]
        elapsed = last['cycle'] - first['cycle']
        row = dict(window=name, start_ns=int(first['cycle']*CLOCK_PERIOD_NS),
                   duration_ns=int(elapsed*CLOCK_PERIOD_NS), cycles=elapsed)
        for counter in FIELDS[2:]:
            row[counter] = last[counter] - first[counter]
        if elapsed != row['compute_cycles']+row['drain_cycles']-row['compute_drain']+row['load_only']+row['control']:
            raise ValueError(f'Invalid cycle accounting in {name}')
        for field, point in [('start_counters', first), ('end_counters', last)]:
            row[field] = {key: point[key] for key in ('cycle', 'issues', 'beats', 'drained', 'ia_writes',
                                                       'writes', 'load_service_cycles', 'compute_cycles',
                                                       'drain_cycles', 'compute_drain')}
        table[name] = row
    return table


def trace_points(lines, start, end, observed, writes, issued):
    points = [dict.fromkeys(FIELDS, 0)]
    points[0]['cycle'] = start
    for line in lines:
        if line.startswith('PV_POINT '):
            values = list(map(int, line.split()[1:]))
            if len(values) != len(FIELDS):
                raise ValueError(f'Incomplete counter trace: {line}')
            points.append(dict(zip(FIELDS, values)))
    if ([p['tile'] for p in points] != [0, *range(TILES+1)]
            or (points[-1]['cycle'], observed, writes) != (end, issued, MATRICES*K)
            or points[-1]['issues'] != issued or points[-1]['beats'] != 128*TILES):
        raise ValueError('Incomplete replay window trace')
    return points


def rtl(out, sim, captures):
    out.mkdir(parents=True, exist_ok=False)
    issued, provenance = prepare_inputs(out, captures)
    run = compile_replay(out, K, 64, sim, ia_window=True, snapshot=True)
    work = out/'rtl'
    work.mkdir()
    for label, source in [('act.mem','act.mem'),('weight.mem','resident.mem'),('plane.mem','plane.mem')]:
        (work/label).symlink_to(out/source)
    params = plusargs(TILES, 1, issued, 16) + [f'+reuse_tiles={REUSE}']
    command([*run, *params, '+pv_windows'], work, work/'rtl.log')
    lines = (work/'rtl.log').read_text().splitlines()
    if 'BW_PASS' not in lines:
        raise ValueError(f'RTL scoreboard failed in {work}')
    start, end, observed, *_, writes = map(int, (work/'metrics.txt').read_text().split())
    points = trace_points(lines, start, end, observed, writes, issued)
    windows = window_table(points)
    cycles = end-start
    workload = dict(input_kind='capture' if captures else 'profile_proxy', inputs=provenance,
                    clock_ns=CLOCK_PERIOD_NS, ops=OPS, cycles=cycles, gops=OPS/(cycles*CLOCK_PERIOD_NS),
                    issues=issued, sha256={f:digest(out/f) for f in ('act.mem','resident.mem','plane.mem')},
                    windows=windows)
    save_csv(out/'tile_counters.csv', points)
    save_csv(out/'windows.csv', [{k:v for k,v in w.items() if k not in ('start_counters','end_counters')} for w in windows.values()])
    write_json(out/'replay.json', workload)
    print(f"RTL PASS: {cycles} cycles, {workload['gops']:.2f} GOPS; {out/'replay.json'}", flush=True)
    return workload


def summarize(workload, watts):
    full = workload['windows']['full']
    cycles = full['cycles']
    duration_us = cycles * workload['clock_ns'] / 1000
    weights = {'first_load': full['load_only'],
               'early_refill': full['load_service_cycles']-full['load_only'],
               'early_resident': cycles-full['load_service_cycles']}
    result = dict(input_kind=workload['input_kind'], cycles=cycles, duration_us=duration_us,
                  effective_gops=workload['gops'], core_dynamic_w=watts, phase_cycles=weights)
    if 'early_resident' in watts:
        result['long_gops_per_w_at_resident_reference'] = workload['gops']/watts['early_resident']

    def energy(mean):
        return dict(mean_dynamic_w=mean, energy_uj=mean*duration_us, gops_per_w=workload['gops']/mean)

    if all(name in watts for name in weights):
        mean = sum(watts[name]*count for name, count in weights.items())/cycles
        result['sampled_full_trace_estimate'] = energy(mean)
    if 'full' in watts:
        result['full_saif'] = energy(watts['full'])
        if 'sampled_full_trace_estimate' in result:
            result['sampled_energy_error_pct'] = 100*(mean/watts['full']-1)
    return result


def write_json(path, data):
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(data, indent=2)+'\n')
    temporary.replace(path)


def elaborate(out, dcp, glbl):
    if (out/'elaborated').is_file():
        return
    command(['vivado','-mode','batch','-source',HERE/'registered_power.tcl','-tclargs','export_window',dcp,out],
            out, out/'export.log')
    write_adapter(out/'core.v', out/'fixture.svh', ia_window=True)
    wire_window_netlist(out/'core.v', out/'pv_bound.v')
    command(['xvlog','pv_bound.v',glbl], out, out/'netlist.log')
    command(['xvlog','--sv','-i',out,'-d','BW_REGISTERED_FIXTURE','-d','BW_NETLIST','-d','BW_IA_WINDOW',
             '-d','V2_ACC_SNAPSHOT','-d',f'BW_K={K}','-d','SOFT_LANES=64',HERE/'tb_stream.sv'],
            out, out/'tb.log')
    command(['xelab','-debug','all','-L','unisims_ver','-L','unimacro_ver','-L','secureip',
             'work.tb_bw','work.glbl','-s','pv_gate'], out, out/'xelab.log')
    (out/'elaborated').touch()


def gate_preflight(out, workload):
    # Validate every beat before paying for SAIF registration, even when the
    # requested first window ends during input loading.
    if (out/'gate_verified').exists():
        return
    script = out/'check_gate.tcl'
    script.write_text('run all\nquit\n')
    log = out/'gate_check.log'
    issued = workload['issues']
    params = plusargs(TILES, 1, issued, 16) + [f'+reuse_tiles={REUSE}', '+pv_windows']
    simulation = ['xsim','pv_gate','-tclbatch',script]
    for arg in params:
        simulation.extend(['-testplusarg', arg[1:]])
    command(simulation, out, log)
    lines = log.read_text().splitlines()
    if 'BW_PASS' not in lines:
        raise ValueError(f'Gate scoreboard failed before SAIF capture: {log}')
    start, end, observed, *_, writes = map(int, (out/'metrics.txt').read_text().split())
    points = trace_points(lines, start, end, observed, writes, issued)
    if window_table(points) != workload['windows']:
        raise ValueError(f'Gate/RTL window counters differ: {log}')
    (out/'gate_verified').touch()


def tcl_counters(counters):
    return ' '.join(f'{key} {value}' for key, value in counters.items())


def window_power(out, name, window, issued, dcp, keep_saif):
    dest = out/name
    dest.mkdir(exist_ok=True)
    saif = dest/'core.saif'
    if not (dest/'done.json').exists():
        if not saif.exists():
            # Each sim starts at time zero and stops at this window's last edge.
            params = plusargs(TILES, 1, issued, 16) + [f'+reuse_tiles={REUSE}']
            env = dict(os.environ, BW_SAIF_SCOPE='/tb_bw/core/u_dut',
                       BW_SAIF_START_NS=str(window['start_ns']), BW_SAIF_DURATION_NS=str(window['duration_ns']),
                       BW_WINDOW_COUNTERS=tcl_counters(window['end_counters']),
                       BW_WINDOW_START_COUNTERS=tcl_counters(window['start_counters']))
            simulation = ['xsim','pv_gate','-tclbatch',HERE.parent/'bandwidth/activity.tcl']
            for arg in params:
                simulation.extend(['-testplusarg', arg[1:]])
            scratch_saif = out/'core.saif'
            if scratch_saif.exists():
                scratch_saif.unlink()  # incomplete previous XSim capture in this owned run directory
            command(simulation, out, dest/'gate.log', env=env)
            if 'WINDOW_PASS' not in (dest/'gate.log').read_text().splitlines() or not scratch_saif.stat().st_size:
                raise ValueError(f'Incomplete gate capture in {dest}')
            scratch_saif.replace(saif)
        command(['vivado','-mode','batch','-source',HERE/'registered_power.tcl','-tclargs','report_window',dcp],
                dest, dest/'report.log')
        watts = float((dest/'dynamic_w.txt').read_text())
        if not math.isfinite(watts) or watts <= 0:
            raise ValueError(f'Invalid dynamic power in {dest}')
        write_json(dest/'done.json', dict(dynamic_w=watts))
        if not keep_saif:
            saif.unlink()
    return json.loads((dest/'done.json').read_text())['dynamic_w']


def power(replay, out, dcp, names, keep_saif):
    import fcntl
    workload = json.loads((replay/'replay.json').read_text())
    for filename, sha in workload['sha256'].items():
        if digest(replay/filename) != sha:
            raise ValueError(f'Replay input changed: {filename}')
    dcp = dcp.resolve(strict=True)
    config = dcp.parent/'config.txt'
    if config.is_file() and 'window_profile=snapshot' not in config.read_text().splitlines():
        raise ValueError(f'Expected a registered window snapshot implementation, see {config}')
    glbl = (Path(os.environ['XILINX_VIVADO'])/'data/verilog/src/glbl.v').resolve(strict=True)
    identity = dict(checkpoint_sha256=digest(dcp), replay_sha256=digest(replay/'replay.json'),
                    flow_sha256={p.name:digest(p) for p in (Path(__file__), HERE/'fixture.py',
                                 HERE/'tb_stream.sv', HERE/'registered_power.tcl', HERE.parent/'bandwidth/activity.tcl')})
    out.mkdir(parents=True, exist_ok=True)
    with (out/'.power.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        job = out/'job.json'
        if job.exists():
            if json.loads(job.read_text()) != identity:
                raise ValueError(f'Use a fresh output directory for this checkpoint, replay or flow: {out}')
        else:
            if any(p.name!='.power.lock' for p in out.iterdir()):
                raise ValueError(f'Power output already contains an unrelated run: {out}')
            write_json(job, identity)
        for name, source in [('act.mem','act.mem'),('weight.mem','resident.mem'),('plane.mem','plane.mem')]:
            link = out/name
            if not link.is_symlink():
                link.symlink_to(replay/source)
            elif link.resolve() != (replay/source).resolve():
                raise ValueError(f'Power input link differs: {link}')
        elaborate(out, dcp, glbl)
        gate_preflight(out, workload)
        for name in dict.fromkeys(names):
            watts = window_power(out, name, workload['windows'][name], workload['issues'], dcp, keep_saif)
            print(f'{name}: {watts:g} W core dynamic', flush=True)
        watts = {n:json.loads((out/n/'done.json').read_text())['dynamic_w'] for n in WINDOWS
                 if (out/n/'done.json').exists()}
        result = summarize(workload, watts)
        write_json(out/'energy.json', result)
        print(json.dumps(result, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='action', required=True)
    for action in ('rtl','power','run'):
        p = sub.add_parser(action)
        p.add_argument('--out', type=Path, required=True)
        if action != 'power':
            p.add_argument('--captures', type=Path, nargs='+', metavar='EXPERT_DIR',
                           help='one captured PV repeated three times, or three captures in replay order')
            p.add_argument('--sim', choices=('vcs','iverilog'), default='vcs')
        if action != 'rtl':
            p.add_argument('--dcp', type=Path, required=True, help='routed registered snapshot DCP')
            p.add_argument('--windows', nargs='+', choices=tuple(WINDOWS), default=DEFAULT_WINDOWS)
            p.add_argument('--keep-saif', action='store_true')
        if action == 'power':
            p.add_argument('--replay', type=Path, required=True, help='completed rtl output directory')
    args = parser.parse_args()
    out = args.out.resolve()
    if args.action == 'run':
        args.dcp = args.dcp.resolve(strict=True)
    if args.action in ('run','rtl'):
        rtl(out, args.sim, args.captures)
    if args.action == 'run':
        power(out, out/'power', args.dcp, args.windows, args.keep_saif)
    elif args.action == 'power':
        power(args.replay.resolve(), out, args.dcp, args.windows, args.keep_saif)


if __name__ == '__main__':
    main()
