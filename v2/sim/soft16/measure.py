"""Measure the soft16 direct-port Phase P workload at 200 MHz."""
import argparse
from contextlib import nullcontext
import csv
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

from run import ROOT, make_reference

HERE = Path(__file__).resolve().parent
BW = HERE.parent / 'bandwidth'
sys.path.insert(0, str(BW))
from sweep import CLOCK_PERIOD_NS, RATES, plot, prepare


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(1024*1024), b''):
            h.update(block)
    return h.hexdigest()


def save_csv(path, rows):
    with path.open('w', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)


def command(args, cwd, log, env=None):
    with log.open('w') as f:
        result = subprocess.run(list(map(str, args)), cwd=cwd, env=env,
                                stdout=f, stderr=subprocess.STDOUT)
    if result.returncode:
        raise RuntimeError(f'command failed ({result.returncode}), see {log}')


def rtl(args):
    replay, out = args.replay.resolve(), args.out.resolve()
    summary, k = prepare(replay)
    tiles = summary['output_tiles']
    if not 1 <= k <= 768 or tiles < 1:
        raise ValueError('unsupported replay dimensions')
    if not args.allow_subset and (tiles != 560 or summary['shape_M_K_N'] != [50,720,2048]
                                  or summary['unique_outputs_checked_per_mode'] != 1024000):
        raise ValueError('expected the full ten-step gate projection; use --allow-subset for smoke')
    out.mkdir(parents=True, exist_ok=False)
    for name in ('act.mem','weight.mem'):
        (out/name).symlink_to((replay/'sim'/name).resolve(strict=True))
    previous = replay/'sim/dense/rtl_outputs.mem'
    with (previous.open() if previous.is_file() else nullcontext()) as reference:
        expected = [4*k*tiles, make_reference(out,k,tiles,reference,lanes=args.lanes)]
    for mode, count in zip(('dense','skip'),expected):
        if count != summary['totals'][mode]['issued_groups']:
            raise ValueError(f'{mode}: reference issue count differs from input replay')
    workload = dict(replay=str(replay), tiles=tiles, k=k, drain_lanes=args.lanes, input_variant=summary.get('input_variant'),
                    bg_injection=summary.get('bg_injection'), issues=expected, checked_previous_outputs=previous.is_file(),
                    effective_macs=k*summary['unique_outputs_checked_per_mode'],
                    sha256={n:digest(out/n) for n in ('act.mem','weight.mem','plane.mem')})
    (out/'workload.json').write_text(json.dumps(workload,indent=2))
    exe = out/'simv'
    if args.sim=='vcs':
        compile_cmd=['vcs','-full64','-sverilog','-top','tb_bw','+define+BG_PE_BEHAVIORAL',
                     '+define+V2_SOFT16_PLANE',f'+define+BW_K={k}',f'+define+SOFT_LANES={args.lanes}']
        run_cmd=[exe]
    else:
        compile_cmd=['iverilog','-g2012','-s','tb_bw','-DBG_PE_BEHAVIORAL',
                     '-DV2_SOFT16_PLANE',f'-DBW_K={k}',f'-DSOFT_LANES={args.lanes}']
        run_cmd=['vvp',exe]
    files=[ROOT/line.strip() for line in (ROOT/'v2/rtl/files.f').read_text().splitlines()
           if line.strip() and not line.startswith('#')]
    command([*compile_cmd,'-o',exe,*files,HERE/'tb_stream.sv'],out,out/'compile.log')
    rows=[]
    saturated={}
    for rate in (RATES if args.action=='sweep' else (128,)):
        for idx,mode in enumerate(('dense','skip')):
            dest=out/str(rate)/mode
            dest.mkdir(parents=True)
            for name in workload['sha256']:
                (dest/name).symlink_to(out/name)
            plus=plusargs(tiles,idx,expected[idx],rate)
            command([*run_cmd,*plus],dest,dest/'rtl.log')
            if 'BW_PASS' not in (dest/'rtl.log').read_text().splitlines():
                raise ValueError(f'{dest}: missing RTL pass')
            metrics=tuple(map(int,(dest/'metrics.txt').read_text().split()))
            start,end,issues,comp,drain,load,ctrl,lc,ld,writes=metrics
            cycles=end-start
            if (cycles != comp+drain+load+ctrl or issues!=expected[idx] or writes!=k*tiles
                    or cycles<=0 or issues>comp):
                raise ValueError(f'{dest}: inconsistent counters')
            if rate*CLOCK_PERIOD_NS>=136 and saturated.setdefault(mode,metrics)!=metrics:
                raise ValueError(f'{dest}: saturated rates differ')
            ns=cycles*CLOCK_PERIOD_NS
            row=dict(gbps=rate,mode=mode,cycles=cycles,latency_ms=ns/1e6,issues=issues,
                     compute_cycles=comp,drain_cycles=drain,cycles_per_drain=drain/(4*tiles),load_only_cycles=load,
                     control_cycles=ctrl,load_compute_overlap=lc,load_drain_overlap=ld,
                     input_rows=writes,drain_lanes=args.lanes,output_beats=tiles*4*8*(256//args.lanes),pe_util_pct=100*issues/cycles,
                     effective_macs=workload['effective_macs'],
                     throughput_gmac_s=workload['effective_macs']/ns)
            row['speedup_vs_dense']=1.0 if idx==0 else rows[-1]['cycles']/cycles
            rows.append(row)
            print(f"{rate} GB/s {mode}: {cycles} cycles, {row['latency_ms']:.6f} ms, "
                  f"{row['speedup_vs_dense']:.5f}x; compute/drain/load-only/control {comp}/{drain}/{load}/{ctrl}",flush=True)
            save_csv(out/'metrics.csv',rows)
    if args.action=='sweep':
        plot(rows,out)


def plusargs(tiles, mode, issues, rate):
    return [f'+tiles={tiles}',f'+skip={mode}',f'+issues={issues}',f'+gbps={rate}']


def power(args):
    out=args.out.resolve()
    dcp=args.core_dcp.resolve(strict=True)
    cfg=(dcp.parent/'config.txt').read_text().splitlines()
    if ('top=v2_gemm_core' not in cfg or 'acc_placement=soft16' not in cfg or
            not any('RESIDENT_TILES=2' in line for line in cfg)):
        raise ValueError('expected the --soft16-core checkpoint and config.txt')
    workload=json.loads((out/'workload.json').read_text())
    lanes = workload.get('drain_lanes',32)
    generics = next(line for line in cfg if line.startswith('generics=')).split('=',1)[1].split()
    if f'ROW_DRAIN_LANES={lanes}' not in generics:
        raise ValueError(f'power checkpoint must use the {lanes}-lane sweep configuration')
    for name,h in workload['sha256'].items():
        if digest(out/name)!=h:
            raise ValueError(f'changed replay file {name}')
    with (out/'metrics.csv').open() as f:
        rows=list(csv.DictReader(f))
    if [(int(r['gbps']),r['mode']) for r in rows] != [(r,m) for r in RATES for m in ('dense','skip')]:
        raise ValueError('complete the RTL sweep first')
    area=out/'power'
    area.mkdir(exist_ok=True)
    command(['vivado','-mode','batch','-source',BW/'power.tcl','-tclargs','export',dcp,area],area,area/'export.log')
    for row in rows:
        rate=int(row['gbps'])
        mode=row['mode']
        orig=out/str(rate)/mode
        dest=area/str(rate)/mode
        dest.mkdir(parents=True,exist_ok=True)
        for name in workload['sha256']:
            if not (dest/name).exists():
                (dest/name).symlink_to(out/name)
        metrics=(orig/'metrics.txt').read_text()
        (dest/'metrics.txt').write_text(metrics)
        start,end=map(int,metrics.split()[:2])
        idx=int(mode=='skip')
        plus=plusargs(workload['tiles'],idx,int(row['issues']),rate)
        command(['bash',BW/'power.sh',dcp,area,workload['k'],rate,start,end,*plus],
                dest,dest/'power.log',env=dict(os.environ,SOFT_LANES=str(lanes),BW_TESTBENCH=str(HERE/'tb_stream.sv')))
        row['core_dynamic_w']=float((dest/'dynamic_w.txt').read_text())
        row['energy_mj']=row['core_dynamic_w']*float(row['latency_ms'])
    save_csv(out/'power.csv',rows)
    plot([{**r, **{key:float(r[key]) for key in ('gbps','latency_ms','pe_util_pct','throughput_gmac_s')}} for r in rows],out)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    sub=parser.add_subparsers(dest='action',required=True)
    for action in ('full','sweep'):
        p=sub.add_parser(action)
        p.add_argument('replay',type=Path)
        p.add_argument('out',type=Path)
        p.add_argument('--lanes',type=int,choices=(32,64),default=64)
        p.add_argument('--sim',choices=('vcs','iverilog'),default='vcs')
        p.add_argument('--allow-subset',action='store_true')
    p=sub.add_parser('power')
    p.add_argument('out',type=Path)
    p.add_argument('--core-dcp',type=Path,required=True)
    args=parser.parse_args()
    if args.action=='power':
        power(args)
    else:
        rtl(args)


if __name__=='__main__':
    main()
