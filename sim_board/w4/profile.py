"""Run a checked NPU program and report cycle-accurate handshakes and latency."""
import argparse
import csv
import json
import os
from pathlib import Path
import re
import subprocess

from vectors import ROOT, generate

HERE = Path(__file__).resolve().parent
STATES = 'IDLE FETCH FETCH_WAIT DECODE LOAD_READ LOAD_WAIT LOAD_SEND LOAD_ACK G_CMD G_STREAM WRITE WRITE_WAIT G_STATUS SM_CMD SM_READ SM_WAIT SM_FEED SM_STREAM RETIRE FAIL'.split()
EVENTS = 'gemm_cmd act_req act_rsp bsc_descriptor weight_req weight_rsp mac_accept mac_retire quant_in output status'.split()


def run(args, cwd, log):
    with log.open('w') as stream:
        subprocess.run(list(map(str, args)), cwd=cwd, stdout=stream, stderr=subprocess.STDOUT, check=True)


def summarize(log, out, cfg, dsp_acc):
    text = log.read_text()
    match = re.search(r'W4_PASS cycles=(\d+) zero_groups=(\d+) skipped=(\d+) weights=(\d+) outputs=(\d+)', text)
    if not match or re.search(r'(?im)^\s*(fatal|error):', text):
        raise RuntimeError(f'RTL checks did not pass: {log}')
    result = dict(zip(('cycles','zero_groups','skipped','weight_requests','outputs'), map(int, match.groups())))
    result['accumulator'] = 'DSP48E1' if dsp_acc else 'fabric'
    result['state_cycles'] = {STATES[int(i)]:int(n) for i,n in re.findall(r'^STATE (\d+) (\d+)',text,re.M)}
    result['load_cycles'] = {('ACT_BG','ACT_SIGN','WEIGHT','QPARAM')[int(i)]:int(n)
                             for i,n in re.findall(r'^LOAD (\d+) (\d+)',text,re.M)}
    events = {}
    for i,n,first,last in re.findall(r'^EVENT (\d+) (\d+) (\d+) (\d+)',text,re.M):
        events[EVENTS[int(i)]] = dict(count=int(n), first=int(first), last=int(last),
                                      span=int(last)-int(first)+1)
    if sum(result['state_cycles'].values()) != result['cycles'] or len(events)!=len(EVENTS):
        raise ValueError('incomplete profiling counters')
    result.update(events=events, period_ns=cfg['period_ns'], ns=result['cycles']*cfg['period_ns'])
    (out/'latency.json').write_text(json.dumps(result, indent=2)+'\n')
    with (out/'events.csv').open('w') as f:
        writer = csv.DictWriter(f, fieldnames=['event','count','first','last','span'])
        writer.writeheader()
        writer.writerows(dict(event=k,**v) for k,v in events.items())
    return result


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('out', type=Path)
    p.add_argument('--sim', choices=('iverilog','verilator','xsim'), default='iverilog')
    p.add_argument('--p', type=int, choices=(2,4,8), default=8)
    p.add_argument('--c', type=int, choices=range(16,257,16), default=256, metavar='16..256')
    p.add_argument('--k', type=int, choices=range(1,769), default=64, metavar='1..768')
    p.add_argument('--seed', type=int, default=20261119)
    p.add_argument('--dense', action='store_true')
    p.add_argument('--dsp-acc', action='store_true', help='use a DSP48E1 accumulator per output lane (XSim or Icarus with Xilinx libraries)')
    p.add_argument('--power', action='store_true', help='place, route, annotate SAIF and report hierarchical power with Vivado')
    args = p.parse_args()
    if args.dsp_acc and args.sim=='verilator':
        p.error('use xsim or iverilog for DSP48E1 primitive simulation')
    if args.power and args.sim=='iverilog':
        p.error('--power requires the SAIF-producing xsim or verilator backend')
    out = args.out.resolve()
    if out.exists() and any(out.iterdir()):
        p.error('use an empty output directory to keep campaigns separate')
    cfg = generate(out,args.p,args.c,args.k,args.seed,not args.dense)
    defs = [f'V2_P={args.p}',f'V2_C={args.c}',f'PROFILE_K={args.k}',f'PROFILE_WORDS={cfg["words"]}',
            f'PROFILE_DEST={cfg["destination"]}',f'PROFILE_SKIP={cfg["skip"]}']
    defs.append(f'V2_W4_DSP_ACC={int(args.dsp_acc)}')
    test = HERE/'tb_npu_w4.sv'
    log = out/'sim.log'
    portable = ['-DBG_PE_BEHAVIORAL', *['-D'+s for s in defs], '-f','rtl_board/filelist.f',test]
    if args.sim=='iverilog':
        vendor = []
        if args.dsp_acc:
            if not os.environ.get('XILINX_VIVADO'):
                p.error('--dsp-acc with Icarus requires XILINX_VIVADO for the UNISIM source')
            base = Path(os.environ['XILINX_VIVADO'])/'data/verilog/src'
            vendor = ['-s','glbl',base/'glbl.v',base/'unisims/DSP48E1.v']
        run(['iverilog','-g2012',*vendor,'-s','tb_npu_w4','-o',out/'profile.vvp',*portable], ROOT, out/'compile.log')
        run(['vvp',out/'profile.vvp'], out, log)
    elif args.sim=='verilator':
        run(['verilator','--cc','--exe','--build','-j','4','-CFLAGS','-std=c++20','--timing','--trace-saif',
             '--trace-max-width','65536','--trace-max-array','16','--output-split','15000',
             '--top-module','tb_npu_w4','-Wno-fatal',*portable,HERE/'saif_main.cpp','--Mdir',out/'obj_dir'],
            ROOT,out/'compile.log')
        run([out/'obj_dir/Vtb_npu_w4'],out,log)
    else:
        sources = [ROOT/s for s in (ROOT/'rtl_board/filelist.f').read_text().splitlines()
                   if s and not s.startswith(('#','+'))]
        glbl = Path(os.environ['XILINX_VIVADO'])/'data/verilog/src/glbl.v'
        run(['xvlog','-sv','-i',ROOT/'rtl_v2',*[v for s in defs for v in ('-d',s)],*sources,test,glbl],out,out/'compile.log')
        run(['xelab','tb_npu_w4','glbl','-L','unisims_ver','-debug','all','-s','profile'],out,out/'elab.log')
        (out/'sample.tcl').write_text('run 20 ns\nopen_saif activity.saif\nlog_saif [get_objects -r /tb_npu_w4/dut/*]\nrun all\nclose_saif\nquit\n')
        run(['xsim','profile','-tclbatch','sample.tcl'],out,log)
    result = summarize(log,out,cfg,args.dsp_acc)
    print(f"PASS: {result['cycles']} cycles; {result['skipped']} shared BG skipped; see {out/'latency.json'}",flush=True)
    if args.sim != 'iverilog' and not (out/'activity.saif').stat().st_size:
        raise RuntimeError('empty SAIF')
    if args.power:
        strip = 'TOP/tb_npu_w4/dut' if args.sim == 'verilator' else 'tb_npu_w4/dut'
        run(['vivado','-mode','batch','-source',HERE/'power.tcl','-tclargs',out/'activity.saif',
             args.p,args.c,strip,int(args.dsp_acc)],out,out/'implementation.log')


if __name__=='__main__':
    main()
