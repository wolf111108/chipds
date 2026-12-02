"""Measure the soft16 direct-port Phase P workload at 200 MHz."""
import argparse
from contextlib import nullcontext
import csv
import hashlib
import json
import os
import re
import shutil
import tempfile
from pathlib import Path
import subprocess
import sys

from fixture import write_adapter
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


def compile_replay(out, k, lanes, sim, ia_window=False, snapshot=False, p=8, c=256):
    """Build once per geometry/feature set. +k=<1..768> selects a runtime width."""
    exe = out.resolve() / 'simv'
    defines = ['BG_PE_BEHAVIORAL', 'V2_SOFT16_PLANE', f'BW_K={k}', f'SOFT_LANES={lanes}',
               f'BW_P={p}', f'BW_C={c}']
    if ia_window:
        defines.append('BW_IA_WINDOW')
    if snapshot:
        defines.append('V2_ACC_SNAPSHOT')
    if sim == 'vcs':
        compile_cmd = ['vcs', '-full64', '-sverilog', '-top', 'tb_bw', *['+define+'+d for d in defines]]
        run_cmd = [exe]
    elif sim == 'iverilog':
        compile_cmd = ['iverilog', '-g2012', '-s', 'tb_bw', *['-D'+d for d in defines]]
        run_cmd = ['vvp', exe]
    elif sim == 'verilator':
        compile_cmd = ['verilator', '--binary', '--timing', '--top-module', 'tb_bw', '-Wno-fatal',
                       '-j', os.environ.get('VERILATOR_JOBS', '2'), *['-D'+d for d in defines]]
        run_cmd = [exe]
    else:
        raise ValueError(f'unknown simulator {sim!r}')
    files = [ROOT/line.strip() for line in (ROOT/'v2/rtl/files.f').read_text().splitlines()
             if line.strip() and not line.startswith('#')]
    command([*compile_cmd, '-o', exe, *files, HERE/'tb_stream.sv'], out, out/'compile.log')
    return run_cmd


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
    run_cmd=compile_replay(out,k,args.lanes,args.sim)
    rows=[]
    saturated={}
    rates={'sweep':RATES, 'full':(128,), 'rtl16':(16,)}
    for rate in rates[args.action]:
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


def freeze_core(source, dest):
    source = source.resolve(strict=True)
    evidence = ROOT/'v2/docs/evidence/soft16_sync_clear_priority_66a39ff'
    if source.name != 'v2_gemm_core_routed.dcp':
        raise ValueError('expected bare routed DCP')
    cfg = (source.parent/'config.txt').read_text().splitlines()
    required = {'tool=2018.3', 'part=xc7vx690tffg1761-2', 'top=v2_gemm_core',
                'generics=P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64 RESIDENT_TILES=2',
                'period_ns=5.000', 'acc_placement=soft16'}
    if not required.issubset(cfg):
        raise ValueError('unexpected bare route configuration')
    def summary(path):
        with path.open() as f:
            return list(csv.DictReader(f))
    if summary(source.parent/'summary.csv') != summary(evidence/'summary.csv'):
        raise ValueError('route summary differs from the published 66a39ff result')
    dest = dest.resolve()
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists():
        raise FileExistsError(dest)
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        stage = Path(tmp)/'freeze'
        stage.mkdir()
        for name in (source.name, 'config.txt', 'summary.csv'):
            shutil.copyfile(source.parent/name, stage/name)
        hashes = {p.name: digest(p) for p in stage.iterdir()}
        if hashes[source.name] != digest(source):
            raise ValueError('checkpoint changed during copy')
        manifest = dict(source=str(source), route_revision='66a39ff', sha256=hashes)
        (stage/'freeze.json').write_text(json.dumps(manifest, indent=2))
        for p in stage.iterdir():
            p.chmod(0o444)
        stage.rename(dest)
    print(f'Frozen {dest/source.name} SHA256 {hashes[source.name]}', flush=True)


def power(args):
    out=args.out.resolve()
    bare = args.bare_dcp is not None
    dcp = (args.bare_dcp if bare else args.registered_dcp).resolve(strict=True)
    if bare:
        manifest = json.loads((dcp.parent/'freeze.json').read_text())
        if (manifest['route_revision'] != '66a39ff' or dcp.name != 'v2_gemm_core_routed.dcp' or
                any(digest(dcp.parent/n) != manifest['sha256'][n]
                    for n in (dcp.name, 'config.txt', 'summary.csv'))):
            raise ValueError('frozen route failed integrity check')
    evidence=ROOT/'v2/docs/evidence/soft16_l64_a4d9244'
    cfg=(dcp.parent/'config.txt').read_text().splitlines()
    if not bare and not {'top=v2_resident_registered','acc_placement=soft16',
            'generics=P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=64'}.issubset(cfg):
        raise ValueError('expected the original --soft16-plane row64 registered DCP')
    with (dcp.parent/'summary.csv').open() as f:
        route=next(csv.DictReader(f))
    if int(route['full_nets'])<=0 or any(int(route[k]) for k in
            ('route_errors','setup_failing','hold_failing','pulse_failing')):
        raise ValueError('expected a fully routed checkpoint meeting timing')
    workload=json.loads((out/'workload.json').read_text())
    original=json.loads((evidence/'workload.json').read_text())
    for key in ('tiles','k','drain_lanes','issues','sha256'):
        if workload[key]!=original[key]:
            raise ValueError(f'workload differs from published BG50 replay: {key}')
    for name,h in original['sha256'].items():
        if digest(out/name)!=h:
            raise ValueError(f'changed replay file {name}')
    smoke=args.action=='power2'
    if smoke:
        area=args.output.resolve()
        if getattr(args, 'resume', False):
            if not bare:
                raise ValueError('--resume requires the frozen bare core')
            saved = json.loads((area/'inputs.json').read_text())
            out = area/'rtl'
            tiles, k = 2, original['k']
            issues = saved['issues']
            published = ROOT/'v2/docs/evidence/soft16_power_activity_dump_e90e26b/inputs.json'
            baseline = json.loads(published.read_text())
            for key in ('tiles','gbps','scope','sha256','source_sha256','issues','dcp_sha256'):
                if saved[key] != baseline[key]:
                    raise ValueError(f'resume manifest differs from published short test: {key}')
            if saved['dcp_sha256'] != digest(dcp) or any(
                    digest(out/n) != h for n,h in saved['sha256'].items()):
                raise ValueError('resume DCP or two-tile vectors changed')
            rows = [dict(gbps=16,mode=m,tiles=tiles,issues=issues[i],output_beats=256)
                    for i,m in enumerate(('dense','skip'))]
        else:
            area.mkdir(parents=True,exist_ok=False)
            source=out
            out=area/'rtl'
            out.mkdir()
            tiles=2
            k=original['k']
            for name in ('act.mem','weight.mem'):
                with (source/name).open('rb') as src, (out/name).open('wb') as dst:
                    for _ in range(tiles*k):
                        dst.write(src.readline())
            issues=[4*k*tiles, make_reference(out,k,tiles,lanes=64)]
            with (source/'plane.mem').open('rb') as src:
                published=b''.join(src.readline() for _ in range(tiles*4*32))
            if published!=(out/'plane.mem').read_bytes():
                raise ValueError('two-tile scoreboard differs from the published BG50 prefix')
            run_cmd=compile_replay(out,k,64,args.sim)
            rows=[]
            for idx,mode in enumerate(('dense','skip')):
                dest=out/'16'/mode
                dest.mkdir(parents=True)
                for name in original['sha256']:
                    (dest/name).symlink_to(out/name)
                command([*run_cmd,*plusargs(tiles,idx,issues[idx],16)],dest,dest/'rtl.log')
                rows.append(dict(gbps=16,mode=mode,tiles=tiles,issues=issues[idx],output_beats=256))
    else:
        tiles=original['tiles']
        issues=original['issues']
        with (out/'metrics.csv').open() as f:
            rows=[r for r in csv.DictReader(f) if int(r['gbps'])==16]
        with (evidence/'metrics_sweep.csv').open() as f:
            expected={r['mode']:r for r in csv.DictReader(f) if int(r['gbps'])==16}
        if [r['mode'] for r in rows]!=['dense','skip']:
            raise ValueError('missing RTL results for 16 GB/s dense and skip')
        area=out/('power16_bare' if bare else 'power16_registered')
        area.mkdir(exist_ok=False)
    report_script=BW/'power.tcl' if bare else HERE/'registered_power.tcl'
    if not getattr(args, 'resume', False):
        (area/'inputs.json').write_text(json.dumps(dict(dcp=str(dcp),dcp_sha256=digest(dcp),
            source_sha256=original['sha256'],tiles=tiles,issues=issues,
            sha256={n:digest(out/n) for n in original['sha256']},gbps=16,scope='tb_bw/core' if bare else 'tb_bw/core/u_dut'),indent=2))
        command(['vivado','-mode','batch','-source',report_script,'-tclargs','export',dcp,area],
                area,area/'export.log')
    env = dict(os.environ, SOFT_LANES='64', BW_TESTBENCH=str(HERE/'tb_stream.sv'))
    if bare:
        env.pop('BW_REGISTERED_POWER', None)
    else:
        env['BW_REGISTERED_POWER'] = str(report_script)
        write_adapter(area/'core.v',area/'fixture.svh')
    for idx,row in enumerate(rows):
        mode=row['mode']
        orig=out/'16'/mode
        if 'BW_PASS' not in (orig/'rtl.log').read_text().splitlines():
            raise ValueError(f'missing RTL scoreboard pass for {mode}')
        metrics=(orig/'metrics.txt').read_text()
        start,end,*counters=map(int,metrics.split())
        keys=('issues','compute_cycles','drain_cycles','load_only_cycles','control_cycles',
              'load_compute_overlap','load_drain_overlap','input_rows')
        if smoke:
            nissue,comp,drain,load,ctrl,overlap,_,writes=counters
            if (nissue!=issues[idx] or writes!=tiles*k or overlap<=0 or
                    end-start!=comp+drain+load+ctrl or end<=start):
                raise ValueError(f'{mode}: invalid two-tile counters')
            row['cycles']=end-start
        else:
            ref=expected[mode]
            if end-start!=int(ref['cycles']) or counters!=[int(ref[k]) for k in keys]:
                raise ValueError(f'{mode}: counters differ from published 16 GB/s results')
        dest=area/mode
        if getattr(args, 'resume', False) and dest.exists():
            gate = (dest/'gate.log').read_text()
            size = re.search(r'^SAIF \d+ close_saif end bytes=(\d+)$', gate, re.M)
            if ('BW_PASS' not in gate.splitlines() or not size or int(size[1]) <= 0 or
                    int(size[1]) != (dest/'core.saif').stat().st_size or
                    (dest/'metrics.txt').read_text() != metrics or
                    any(digest(dest/n) != h for n,h in saved['sha256'].items())):
                raise ValueError(f'{mode}: incomplete or inconsistent gate run. Preserve it and finish it before resuming.')
            command(['vivado','-mode','batch','-source',report_script,'-tclargs','report',dcp],
                    dest,dest/'report_resume.log',env=env)
        else:
            dest.mkdir()
            for name in original['sha256']:
                (dest/name).symlink_to(out/name)
            (dest/'metrics.txt').write_text(metrics)
            plus=plusargs(tiles,idx,issues[idx],16)
            command(['bash',BW/'power.sh',dcp,area,original['k'],16,start,end,*plus],
                    dest,dest/'power.log',env=env)
        row['core_dynamic_w']=float((dest/'dynamic_w.txt').read_text())
        row['latency_ms']=(end-start)*CLOCK_PERIOD_NS/1e6
        row['energy_mj']=row['core_dynamic_w']*row['latency_ms']
        print(f"{mode}: {row['core_dynamic_w']} W, {row['energy_mj']:.6f} mJ",flush=True)
    save_csv(area/'power.csv',rows)
    if bare:
        from component_power import write_components
        write_components(area, rows)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    sub=parser.add_subparsers(dest='action',required=True)
    for action in ('full','sweep','rtl16'):
        p=sub.add_parser(action)
        p.add_argument('replay',type=Path)
        p.add_argument('out',type=Path)
        p.add_argument('--lanes',type=int,choices=(32,64),default=64)
        p.add_argument('--sim',choices=('vcs','iverilog','verilator'),default='vcs')
        p.add_argument('--allow-subset',action='store_true')
    p=sub.add_parser('power')
    p.add_argument('out',type=Path)
    checkpoint = p.add_mutually_exclusive_group(required=True)
    checkpoint.add_argument('--registered-dcp',type=Path)
    checkpoint.add_argument('--bare-dcp',type=Path,help='checkpoint saved by freeze-core')
    p=sub.add_parser('power2',help='two consecutive BG50 tiles, RTL + registered gate power')
    p.add_argument('out',type=Path,help='existing complete row64 BG50 sweep directory')
    p.add_argument('output',type=Path,help='two-tile result directory')
    p.add_argument('--resume',action='store_true',help='reuse validated two-tile bare-core gate captures')
    checkpoint = p.add_mutually_exclusive_group(required=True)
    checkpoint.add_argument('--registered-dcp',type=Path)
    checkpoint.add_argument('--bare-dcp',type=Path,help='checkpoint saved by freeze-core')
    p.add_argument('--sim',choices=('vcs','iverilog','verilator'),default='vcs')
    p=sub.add_parser('freeze-core',help='archive the closed bare core and hash its checkpoint')
    p.add_argument('source',type=Path)
    p.add_argument('dest',type=Path)
    args=parser.parse_args()
    if args.action=='freeze-core':
        freeze_core(args.source,args.dest)
        return
    if args.action in ('power','power2'):
        power(args)
    else:
        rtl(args)


if __name__=='__main__':
    main()
