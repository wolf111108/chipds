#!/usr/bin/env python3
"""One-command, dependency-light real-RTL regression. Python 3.10+, Icarus 12+.

Examples:
  python sim_board/run.py
  python sim_board/run.py --suite full --physical --check-checker
  python sim_board/run.py --p 4 --c 80 --seed 7 --backend axi
"""
from __future__ import annotations
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from sim_board.generate import generate

SIM_SOURCES=['sim_board/rv_check.sv','sim_board/mem_model.sv','sim_board/axi512_model.sv','sim_board/memory_env.sv']


def source_files() -> list[str]:
    lines=(ROOT/'rtl_board/filelist.f').read_text().splitlines()
    return [s.strip() for s in lines if s.strip() and not s.lstrip().startswith(('#','+'))]


def hashes() -> dict[str,str]:
    folders=['rtl_npu','rtl_board','sim_board','host/board_v1','rtl_v2','rtl/dsp','rtl/bg_pe']
    files=[]
    for folder in folders:
        files.extend(p for p in (ROOT/folder).rglob('*') if p.is_file() and p.suffix in {'.py','.v','.sv','.svh','.vh','.f'} and '__pycache__' not in p.parts and 'out' not in p.parts)
    return {str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(files)}


def main() -> int:
    parser=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--suite',choices=['smoke','full'],default='smoke')
    parser.add_argument('--p',type=int,choices=[2,4,8],default=2)
    parser.add_argument('--c',type=int,default=16)
    parser.add_argument('--seed',type=int,default=1)
    parser.add_argument('--backend',choices=['native','axi','both'],default='both')
    parser.add_argument('--physical',action='store_true',help='also run real UART-pin end-to-end smoke')
    parser.add_argument('--check-checker',action='store_true',help='require intentional golden corruption to fail')
    parser.add_argument('--waves',action='store_true')
    parser.add_argument('--timeout',type=int,default=300,help='wall-clock limit per tool invocation')
    parser.add_argument('--out',type=Path)
    args=parser.parse_args()
    if not 16<=args.c<=256 or args.c%16:parser.error('C must be a multiple of 16 in 16..256')
    if args.seed<1 or args.seed>2**31-1:parser.error('seed must be in 1..2^31-1')
    if args.timeout<=0:parser.error('timeout must be positive')
    out=(args.out or ROOT/'sim_board/out'/f'{args.suite}_p{args.p}_c{args.c}_seed{args.seed}').resolve()
    out.mkdir(parents=True,exist_ok=True)
    result={'schema':1,'status':'RUNNING','baseline_commit':'2956a1683b52a9d189afbd53df4c6b78ff20393b',
            'started':datetime.now(timezone.utc).isoformat(),'configuration':vars(args)|{'out':str(out)},
            'source_sha256':hashes(),'checks':[],'not_run':['UVM licensed simulator','real AMD divider/MIG IP','Vivado synthesis/place/route','physical FPGA']}
    report=out/'results.json'
    def save():report.write_text(json.dumps(result,indent=2,default=str)+'\n')
    save()
    def execute(name,command,marker=None,expected_failure=False):
        start=time.monotonic();log=out/(name+'.log')
        print(f'[{name}] {" ".join(str(x) for x in command)}',flush=True)
        try:
            completed=subprocess.run([str(x) for x in command],cwd=ROOT,capture_output=True,text=True,timeout=args.timeout)
            text=completed.stdout+completed.stderr;code=completed.returncode
        except subprocess.TimeoutExpired as exc:
            def txt(s):return s.decode(errors='replace') if isinstance(s,bytes) else (s or '')
            text=txt(exc.stdout)+txt(exc.stderr)+'\nRUNNER_TIMEOUT\n';code=124
        log.write_text(text)
        ok=((code!=0 and code!=124) if expected_failure else code==0) and (marker is None or marker in text)
        if not expected_failure and re.search(r'\b(?:FATAL|ERROR):',text):ok=False
        entry={'name':name,'command':[str(x) for x in command],'returncode':code,'expected_failure':expected_failure,
               'pass':ok,'seconds':round(time.monotonic()-start,3),'log':str(log.relative_to(out)),
               'pass_lines':[line for line in text.splitlines() if '_PASS' in line or 'AXI_ORDER_COVERAGE' in line]}
        result['checks'].append(entry);save()
        for line in entry['pass_lines']:print(line,flush=True)
        if not ok:raise RuntimeError(f'{name} failed; see {log}\n{text[-2500:]}')
        return text
    try:
        iv=os.environ.get('IVERILOG') or shutil.which('iverilog')
        vvp=os.environ.get('VVP') or shutil.which('vvp')
        if not iv or not vvp:raise FileNotFoundError('Install Icarus Verilog 12+ (iverilog and vvp on PATH). Missing tools are NOT a pass.')
        iv=[iv]+(['-B',os.environ['IVL_BASE']] if os.environ.get('IVL_BASE') else [])
        result['tools']={'python':sys.version,'iverilog':subprocess.run(iv+['-V'],capture_output=True,text=True).stdout,
                         'vvp':subprocess.run([vvp,'-V'],capture_output=True,text=True).stderr}
        execute('python_reference',[sys.executable,'-m','unittest','sim_board.test_reference','-v'],marker='OK')
        generate(out/'vectors',args.p,args.c,args.seed,args.suite=='full')
        result['vectors_sha256']=hashlib.sha256((out/'vectors/traffic.txt').read_bytes()).hexdigest()
        def compile_tb(name,top,defines=(),extra_sources=()):
            executable=out/(name+'.vvp')
            command=iv+['-g2012','-Wall','-DBG_PE_BEHAVIORAL',f'-DV2_P={args.p}',f'-DV2_C={args.c}',*defines,'-s',top,'-c','rtl_board/filelist.f',*SIM_SOURCES,*extra_sources,f'sim_board/{top}.sv','-o',str(executable)]
            execute(name+'_compile',command)
            return executable
        divider=compile_tb('divider','tb_divider')
        execute('divider',[vvp,divider,f'+VECTORS={out}/vectors/division.txt'],'DIVIDER_PASS')
        divider_stub=compile_tb('divider_ip_interface_emulator','tb_divider',['-DDIV_USE_IP=1'],['sim_board/vc709_divider_stub.sv'])
        execute('divider_ip_interface_emulator',[vvp,divider_stub,f'+VECTORS={out}/vectors/division.txt'],'DIVIDER_PASS')
        uart=compile_tb('uart','tb_uart')
        execute('uart',[vvp,uart],'UART_PASS')
        memory=compile_tb('memory','tb_memory')
        memory_log=execute('memory',[vvp,memory,f'+SEED={args.seed}'],'MEMORY_PASS')
        coverage=re.search(r'aw_first=(\d+) w_first=(\d+)',memory_log)
        if not coverage or min(map(int,coverage.groups()))==0:raise RuntimeError('AXI AW-before-W and W-before-AW coverage is missing')
        last_executable=None
        for backend in ([0,1] if args.backend=='both' else [int(args.backend=='axi')]):
            name='board_axi' if backend else 'board_native'
            executable=compile_tb(name,'tb_board',[f'-DTB_AXI={backend}'])
            command=[vvp,executable,f'+TRAFFIC={out}/vectors/traffic.txt',f'+SEED={args.seed}']
            if args.waves:command+=['+WAVES']
            execute(name,command,'BOARD_PASS');last_executable=executable
        if args.physical:
            generate(out/'physical_vectors',args.p,args.c,args.seed,physical=True)
            executable=compile_tb('board_physical','tb_board',['-DTB_AXI=1','-DTB_PHYSICAL=1'])
            execute('board_physical',[vvp,executable,f'+TRAFFIC={out}/physical_vectors/traffic.txt',f'+SEED={args.seed}'],'BOARD_PASS')
        if args.check_checker:
            lines=(out/'vectors/traffic.txt').read_text().splitlines()
            # Flip first PING expectation, keeping all stimulus intact.
            parts=lines[0].split();parts[3]=f'{int(parts[3],16)^(1<<96):064x}';lines[0]=' '.join(parts)
            bad=out/'bad_expected.txt';bad.write_text('\n'.join(lines)+'\n')
            execute('checker_negative',[vvp,last_executable,f'+TRAFFIC={bad}',f'+SEED={args.seed}'],'BOARD_MISMATCH',True)
        result['status']='PASS'
    except (FileNotFoundError,RuntimeError,OSError) as exc:
        result['status']='FAIL';result['error']=str(exc);print(str(exc),file=sys.stderr)
    finally:
        result['finished']=datetime.now(timezone.utc).isoformat();save()
    print(f"{result['status']}: {report}")
    return 0 if result['status']=='PASS' else 2

if __name__=='__main__':raise SystemExit(main())
