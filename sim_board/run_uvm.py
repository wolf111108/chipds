#!/usr/bin/env python3
"""Run the board UVM agent/sequence/scoreboard using VCS or Questa.

This entry point never labels a dry-run, absent tool, or UVM error as PASS.
The generated traffic/oracles are identical to the portable RTL regression.
"""
from __future__ import annotations
import argparse
from datetime import datetime,timezone
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT))
from sim_board.generate import generate
from sim_board.run import source_files,hashes,SIM_SOURCES


def main()->int:
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--sim',choices=['vcs','questa'],default='vcs')
    p.add_argument('--suite',choices=['smoke','full'],default='full')
    p.add_argument('--p',type=int,choices=[2,4,8],default=2)
    p.add_argument('--c',type=int,default=16)
    p.add_argument('--seed',type=int,default=1)
    p.add_argument('--backend',choices=['native','axi'],default='axi')
    p.add_argument('--uvm-home',type=Path,help='Questa: UVM 1.2 root containing src/uvm_pkg.sv')
    p.add_argument('--dry-run',action='store_true')
    p.add_argument('--timeout',type=int,default=1800)
    p.add_argument('--out',type=Path)
    a=p.parse_args()
    if a.c<16 or a.c>256 or a.c%16:p.error('C must be 16..256 and divisible by 16')
    out=(a.out or ROOT/'sim_board/out'/f'uvm_{a.sim}_{a.suite}_p{a.p}_c{a.c}_seed{a.seed}').resolve();out.mkdir(parents=True,exist_ok=True)
    generate(out/'vectors',a.p,a.c,a.seed,a.suite=='full')
    sources=[str(ROOT/s) for s in source_files()+SIM_SOURCES+['sim_board/uvm/board_host_if.sv','sim_board/uvm/board_uvm_pkg.sv','sim_board/uvm/tb_board_uvm.sv']]
    inc=[f'+incdir+{ROOT}/rtl_v2']
    defines=['+define+BG_PE_BEHAVIORAL',f'+define+V2_P={a.p}',f'+define+V2_C={a.c}',f'+define+TB_AXI={int(a.backend=="axi")}']
    plusargs=[f'+TRAFFIC={out}/vectors/traffic.txt',f'+SEED={a.seed}','+UVM_MAX_QUIT_COUNT=1']
    if a.sim=='vcs':
        commands=[['vcs','-full64','-sverilog','-timescale=1ns/1ps','-ntb_opts','uvm-1.2',*inc,*defines,*sources,'-top','tb_board_uvm','-o',str(out/'simv')],
                  [str(out/'simv'),*plusargs,f'+ntb_random_seed={a.seed}']]
        tools=['vcs']
    else:
        if not a.uvm_home:p.error('--uvm-home is required for Questa')
        uvm=(a.uvm_home/'src').resolve()
        if not (uvm/'uvm_pkg.sv').is_file():p.error('uvm_pkg.sv missing under --uvm-home/src')
        commands=[['vlib',str(out/'work')],
                  ['vlog','-sv','-work',str(out/'work'),'+define+UVM_NO_DPI',f'+incdir+{uvm}',*inc,*defines,str(uvm/'uvm_pkg.sv'),*sources],
                  ['vsim','-c','-lib',str(out/'work'),'tb_board_uvm',*plusargs,'-sv_seed',str(a.seed),'-do','onerror {quit -code 1}; run -all; quit -code 0']]
        tools=['vlib','vlog','vsim']
    result={'status':'DRY_RUN' if a.dry_run else 'RUNNING','started':datetime.now(timezone.utc).isoformat(),
            'commands':commands,'source_sha256':hashes(),'checks':[]}
    report=out/'results.json'
    def save():report.write_text(json.dumps(result,indent=2)+'\n')
    save()
    if a.dry_run:
        print(json.dumps(commands,indent=2));print(f'DRY_RUN, not simulated: {report}');return 0
    try:
        for tool in tools:
            if not shutil.which(tool):raise FileNotFoundError(f'{tool} not found; load your licensed simulator environment')
        for i,cmd in enumerate(commands):
            print(' '.join(cmd),flush=True)
            r=subprocess.run(cmd,cwd=out,capture_output=True,text=True,timeout=a.timeout)
            text=r.stdout+r.stderr;log=out/f'step_{i}.log';log.write_text(text)
            result['checks'].append({'returncode':r.returncode,'log':log.name});save()
            if r.returncode:raise RuntimeError(f'tool step {i} failed: {log}')
        if 'UVM_BOARD_PASS' not in text or re.search(r'UVM_(ERROR|FATAL)\s+(?:@|:.*[1-9])',text):
            raise RuntimeError('UVM pass marker absent or errors reported; inspect last step log')
        result['status']='PASS'
    except (OSError,RuntimeError,subprocess.TimeoutExpired) as exc:
        result['status']='FAIL';result['error']=str(exc);print(exc,file=sys.stderr)
    finally:
        result['finished']=datetime.now(timezone.utc).isoformat();save()
    print(f"{result['status']}: {report}");return 0 if result['status']=='PASS' else 2

if __name__=='__main__':raise SystemExit(main())
