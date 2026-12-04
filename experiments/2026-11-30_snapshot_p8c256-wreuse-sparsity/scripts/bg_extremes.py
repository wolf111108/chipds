"""32-tile BG2 sparsity endpoint experiment on the 64-lane bare core."""
import argparse
import json
import os
import re
from pathlib import Path
import sys

import numpy as np

REPO_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from component_power import write_components
from replay_lib import BW_DIR as BW, CLOCK_PERIOD_NS, SOFT16_DIR as HERE, command, compile_replay, digest, plusargs, save_csv
from run import make_reference

TILES, K, RATE, LANES = 32, 720, 16, 64
GROUPS = TILES * K * 4
MACS = TILES * 8 * K * 256
TARGETS = {'table-extrema': (2391, 9058), 'full-pack': (2391, 9051), 'native': (2432, 9058)}  # basis points
FILES = ('act.mem', 'weight.mem', 'plane.mem')
MODES = ('dense', 'skip')


def generate_ia(rng, zero, tokens=8):
    """Sample signed A8 conditioned on the RTL zero mask at each K and plane."""
    values = np.arange(-128, 128, dtype=np.int16)
    magnitude = np.where(values < 0, ~values, values)
    digits = (magnitude[:, None] >> np.arange(0, 8, 2)) & 3
    digits[:, 0] += values < 0
    nonzero = digits != 0
    result = np.empty((len(zero), tokens), dtype=np.int16)
    for code in range(16):
        mask = (code & (1 << np.arange(4))) != 0
        pending = np.flatnonzero(np.all(zero == mask, axis=1))
        candidates = np.flatnonzero(~nonzero[:, mask].any(axis=1))
        while pending.size:
            sample = rng.choice(candidates, size=(pending.size, tokens))
            good = (nonzero[sample].any(axis=1) == ~mask).all(axis=1)
            result[pending[good]] = values[sample[good]]
            pending = pending[~good]
    return result.astype(np.int8)


def prepare(root, profile, seed):
    root.mkdir(parents=True, exist_ok=False)
    streams = np.random.SeedSequence(seed).spawn(4)
    order = np.random.default_rng(streams[0]).permutation(GROUPS)
    rng = np.random.default_rng(streams[1])
    with (root/'weight.mem').open('w') as f:
        for tile in range(TILES):
            # Uniform random packed bytes give two independent signed W4 nibbles.
            for row in rng.integers(256, size=(K, 128), dtype=np.uint8):
                print(row[::-1].tobytes().hex(), file=f)
    for i, (case, bp) in enumerate(zip(('low','high'), TARGETS[profile])):
        area = root/case
        area.mkdir()
        (area/'weight.mem').symlink_to('../weight.mem')
        count = (GROUPS * bp + 5000) // 10000
        zero = np.zeros(GROUPS, dtype=bool)
        zero[order[:count]] = True
        zero = zero.reshape(-1, 4)
        act = generate_ia(np.random.default_rng(streams[2+i]), zero)
        with (area/'act.mem').open('w') as f:
            for row in act:
                print(row[::-1].tobytes().hex(), file=f)
        skip = make_reference(area, K, TILES, lanes=LANES)
        if skip != GROUPS-count:
            raise ValueError('serialized A8 golden disagrees with target mask')
        manifest = dict(case=case, profile=profile, seed=seed, target_percent=bp/100,
                        actual_percent=100*count/GROUPS, issues=[GROUPS,skip],
                        tiles=TILES, k=K, gbps=RATE, groups=GROUPS, zero_groups=count,
                        zero_by_tile_plane=zero.reshape(TILES,K,4).sum(axis=1).tolist(),
                        sha256={n:digest(area/n) for n in FILES})
        (area/'inputs.json').write_text(json.dumps(manifest,indent=2))
        print(f'{case}: {count}/{GROUPS} zero groups; {skip} skip issues',flush=True)


def inputs(area):
    data = json.loads((area/'inputs.json').read_text())
    if any(digest(area/n) != data['sha256'][n] for n in FILES):
        raise ValueError(f'changed operands or reference in {area}')
    return data


def link_vectors(dest, area):
    dest.mkdir(parents=True, exist_ok=True)
    for name in FILES:
        if not (dest/name).exists():
            (dest/name).symlink_to(area/name)
        elif not (dest/name).samefile(area/name):
            raise ValueError(f'unexpected vector {dest/name}')


def rtl_rows(area, data, run=None, rate=RATE, output=None):
    rows = []
    for i,mode in enumerate(MODES):
        dest = (output if output is not None else area/'rtl')/mode
        if run is not None:
            link_vectors(dest, area)
            command([*run,*plusargs(TILES,i,data['issues'][i],rate)],dest,dest/'rtl.log')
        if 'BW_PASS' not in (dest/'rtl.log').read_text().splitlines():
            raise ValueError(f'missing scoreboard pass in {dest}')
        start,end,issues,comp,drain,load,ctrl,lc,ld,writes = map(int,(dest/'metrics.txt').read_text().split())
        cycles = end-start
        if (issues != data['issues'][i] or writes != TILES*K or lc <= 0 or
                cycles != comp+drain+load+ctrl or cycles <= 0):
            raise ValueError(f'inconsistent stream counters in {dest}')
        ns = cycles*CLOCK_PERIOD_NS
        rows.append(dict(case=data['case'],mode=mode,bg_zero_percent=data['actual_percent'],
                         gbps=rate,tiles=TILES,start=start,end=end,cycles=cycles,
                         compute_cycles=comp,drain_cycles=drain,load_only_cycles=load,
                         control_cycles=ctrl,load_compute_overlap=lc,load_drain_overlap=ld,
                         input_rows=writes,issues=issues,pe_util_pct=100*issues/cycles,
                         latency_ms=ns/1e6,throughput_gmac_s=MACS/ns,
                         speedup_vs_dense=rows[0]['cycles']/cycles if i else 1.0))
    return rows


def rtl(root, sim):
    work = root/'compile'
    work.mkdir(exist_ok=True)
    run = compile_replay(work,K,LANES,sim)
    rows = []
    for case in ('low','high'):
        area = root/case
        rows.extend(rtl_rows(area,inputs(area),run))
    save_csv(root/'metrics.csv',rows)


def high_bandwidth(root, sim, ia_window=False):
    area = root/'high'
    data = inputs(area)
    dest = root/('high-bandwidth-ia128' if ia_window else 'high-bandwidth')
    dest.mkdir(exist_ok=True)
    work = dest/'compile'
    work.mkdir(exist_ok=True)
    run = compile_replay(work,K,LANES,sim,ia_window=ia_window)
    rows = []
    saturated = {}
    row_bytes = 8 + 128  # useful IA and W bytes per K position
    port_bytes = 256 if ia_window else row_bytes
    for rate in (16,20,24,27,28,32,64,128):
        service = min(rate*CLOCK_PERIOD_NS,port_bytes)
        for row in rtl_rows(area,data,run,rate,dest/str(rate)):
            log = (dest/str(rate)/row['mode']/'rtl.log').read_text()
            counts = re.search(r'^INPUT_WRITES ia=(\d+) weight=(\d+)$',log,re.M)
            expected_ia = TILES*((K+15)//16 if ia_window else K)
            if not counts or tuple(map(int,counts.groups())) != (expected_ia,TILES*K):
                raise ValueError('input write counts differ from tile dimensions')
            row.update(input_cap_gbps=service/CLOCK_PERIOD_NS,
                       sustained_payload_cap_gbps=min(service,row_bytes)/CLOCK_PERIOD_NS,
                       ia_write_bytes=128 if ia_window else 8,
                       ia_writes=int(counts[1]),weight_writes=int(counts[2]),
                       compute_issue_pct=100*row['issues']/row['compute_cycles'],
                       input_floor_cycles=max(TILES*K,(TILES*K*row_bytes+service-1)//service))
            if row['cycles'] < row['input_floor_cycles']:
                raise ValueError('latency below input service floor')
            if service == port_bytes:
                counters = tuple(row[k] for k in ('cycles','issues','compute_cycles',
                    'drain_cycles','load_only_cycles','control_cycles','load_compute_overlap',
                    'load_drain_overlap','input_rows'))
                if saturated.setdefault(row['mode'],counters) != counters:
                    raise ValueError('saturated input rates produced different counters')
            rows.append(row)
            print(f"{rate} GB/s {row['mode']}: {row['cycles']} cycles, "
                  f"{row['load_only_cycles']} load-only, {row['speedup_vs_dense']:.4f}x",
                  flush=True)
    save_csv(dest/'metrics.csv',rows)


def gate_complete(dest, metrics):
    if not all((dest/n).is_file() for n in ('gate.log','metrics.txt','core.saif')):
        return False
    log = (dest/'gate.log').read_text()
    size = re.search(r'^SAIF \d+ close_saif end bytes=(\d+)$', log, re.M)
    return bool(size and int(size[1]) == (dest/'core.saif').stat().st_size > 0
                and 'BW_PASS' in log.splitlines() and (dest/'metrics.txt').read_bytes()==metrics)


def power(root, dcp):
    frozen = json.loads((dcp.parent/'freeze.json').read_text())
    if (dcp.name != 'v2_gemm_core_routed.dcp' or frozen['route_revision'] != '66a39ff' or
            any(digest(dcp.parent/n) != frozen['sha256'][n] for n in (dcp.name,'summary.csv','config.txt'))):
        raise ValueError('invalid frozen 66a39ff bare checkpoint')
    work = root/'power'
    work.mkdir(exist_ok=True)
    script = BW/'power.tcl'
    env = dict(os.environ, SOFT_LANES=str(LANES), BW_TESTBENCH=str(HERE/'tb_stream.sv'))
    env.pop('BW_REGISTERED_POWER',None)
    command(['vivado','-mode','batch','-source',script,'-tclargs','export',dcp,work], work,work/'export.log')
    combined = []
    for case in ('low','high'):
        area = root/case
        data = inputs(area)
        rows = rtl_rows(area,data)
        for i,row in enumerate(rows):
            mode = row['mode']
            dest = work/case/mode
            link_vectors(dest, area)
            metrics = (area/'rtl'/mode/'metrics.txt').read_bytes()
            identity = dict(mode=mode,inputs=data,checkpoint_sha256=frozen['sha256'][dcp.name],
                            scope='tb_bw/core',start=row['start'],end=row['end'],
                            testbench=digest(HERE/'tb_stream.sv'),activity=digest(BW/'activity.tcl'))
            key = dest/'capture.json'
            if key.exists() and json.loads(key.read_text()) != identity:
                raise ValueError(f'capture identity changed: {dest}')
            reuse = key.exists() and gate_complete(dest,metrics)
            key.write_text(json.dumps(identity,indent=2))
            if reuse:
                command(['vivado','-mode','batch','-source',script,'-tclargs','report',dcp],
                        dest,dest/'report.log',env=env)
            else:
                (dest/'metrics.txt').write_bytes(metrics)
                command(['bash',BW/'power.sh',dcp,work,K,RATE,row['start'],row['end'],
                         *plusargs(TILES,i,row['issues'],RATE)],dest,dest/'power.log',env=env)
            if not gate_complete(dest,metrics):
                raise ValueError(f'incomplete SAIF capture in {dest}')
            watts = float((dest/'dynamic_w.txt').read_text())
            row.update(core_dynamic_w=watts,energy_mj=watts*row['latency_ms'],
                       dynamic_eff_gops_w=2*row['throughput_gmac_s']/watts)
            combined.append(row)
            save_csv(work/'power.csv',combined)
        write_components(work/case,rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='stage',required=True)
    for stage in ('prepare','rtl','high-bandwidth','power'):
        p = sub.add_parser(stage)
        p.add_argument('out',type=Path)
        if stage=='prepare':
            p.add_argument('--profile',choices=TARGETS,default='table-extrema')
            p.add_argument('--seed',type=int,default=20261130)
        elif stage in ('rtl','high-bandwidth'):
            if stage=='high-bandwidth':
                p.add_argument('--ia-window',action='store_true',help='write 16 K positions per IA beat')
            p.add_argument('--sim',choices=('vcs','iverilog'),default='vcs')
        else:
            p.add_argument('--bare-dcp',type=Path,required=True)
    args = parser.parse_args()
    root = args.out.resolve()
    if args.stage=='prepare':
        prepare(root,args.profile,args.seed)
    elif args.stage=='rtl':
        rtl(root,args.sim)
    elif args.stage=='high-bandwidth':
        high_bandwidth(root,args.sim,args.ia_window)
    else:
        power(root,args.bare_dcp.resolve(strict=True))


if __name__=='__main__':
    main()
