"""Fresh XSim snapshots for the dense two-tile soft16/L64 fixture bit-0 check."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import uuid

PIN = r'core.\launch_q_reg[weight_data][0] .Q'
BIND = 'initial force ' + PIN + ' = weight_data[0];'
SCOPE = r'''
current_scope /tb_bw/core
set hits {}
foreach s [get_scopes *] {
    set leaf [lindex [split [string trim $s] /] end]
    if {[string trimleft $leaf "\\"] eq {launch_q_reg[weight_data][0]}} {lappend hits $s}
}
if {[llength $hits] != 1} {error "bit0 FF matches: $hits"}
current_scope [lindex $hits 0]
set qp [get_objects Q]
if {[llength $qp] != 1} {error "bit0 Q matches: $qp"}
puts "FF_SCOPE [current_scope] pin=$qp"
current_scope /tb_bw
'''
B_TCL = '''
run 155 ns
foreach target {0 1 0} {
    puts "LITERAL want=$target q=[get_value -radix bin $qp] dut=[get_value -radix bin {/tb_bw/core/u_dut/weight_data[0]}]"
    run 10 ns
}
puts LITERAL_COMPLETE
quit
'''


def sha(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(1048576), b''):
            h.update(block)
    return h.hexdigest()


def run_case(mode, out, dense, tb, source, glbl, probe):
    work = out / mode
    work.mkdir()
    fixture = source.read_text()
    if fixture.splitlines().count(BIND) != 1:
        raise ValueError('expected exactly one bit0 binding: ' + BIND)
    marker = 'FIXTURE_' + mode + '_' + uuid.uuid4().hex
    if mode == 'A':
        anchor = 'puts "WRITE k='
        if probe.count(anchor) != 1:
            raise ValueError('write-probe version mismatch')
        tcl = probe.replace(anchor, 'puts "DYNAMIC k=$k q=[val $qp]"\n            ' + anchor)
    else:
        toggle = ('initial begin\n' + '\n'.join(
            f"  #{delay} force {PIN} = 1'b{bit};" for delay, bit in [(150,0),(10,1),(10,0)]
        ) + '\nend')
        fixture = '\n'.join(toggle if line == BIND else line for line in fixture.splitlines()) + '\n'
        tcl = B_TCL
    (work/'fixture.svh').write_text(fixture + f'\ninitial $display("{marker}");\n')
    shutil.copyfile(tb, work/'tb_stream.sv')
    (work/'probe.tcl').write_text(SCOPE + tcl)
    for name in ('act.mem','weight.mem','plane.mem'):
        (work/name).symlink_to((dense/name).resolve(strict=True))
    snapshot = 'bit0_' + mode
    commands = [
        ['xvlog', str(dense.parent/'core.v'), str(glbl)],
        ['xvlog','--sv','-i','.', '-d','BW_REGISTERED_FIXTURE','-d','SOFT_LANES=64',
         '-d','BW_NETLIST','-d','BW_K=720','-d','RATE=80','tb_stream.sv'],
        ['xelab','-debug','all','-L','unisims_ver','-L','unimacro_ver','-L','secureip',
         'work.tb_bw','work.glbl','-s',snapshot],
        ['xsim',snapshot,'-tclbatch','probe.tcl','-testplusarg','tiles=2',
         '-testplusarg','skip=0','-testplusarg','issues=5760','-testplusarg','gbps=16'],
    ]
    for i, command in enumerate(commands):
        log = work/f'{i}-{command[0]}.log'
        print(f'{mode} {command[0]}   {log}', flush=True)
        with log.open('w') as f:
            subprocess.run(command,cwd=work,stdout=f,stderr=subprocess.STDOUT,
                           stdin=subprocess.DEVNULL,check=True)
    lines = log.read_text(errors='replace').splitlines()
    complete = 'WRITE_PROBE_COMPLETE' if mode == 'A' else 'LITERAL_COMPLETE'
    if marker not in lines or complete not in lines:
        raise ValueError(f'{mode}: missing build marker or completion in {log}')
    if mode == 'B':
        values = [l for l in lines if l.startswith('LITERAL ')]
        if len(values) != 3:
            raise ValueError('incomplete literal observations')
        return {'rows':values,'tracks_literal': values == [f'LITERAL want={n} q={n} dut={n}' for n in (0,1,0)]}
    values = [l for l in lines if l.startswith('WRITE ')]
    pins = [l for l in lines if l.startswith('DYNAMIC ')]
    if len(pins)!=5 or len(values)!=5:
        raise ValueError('incomplete dynamic observations')
    ok = all(l.endswith(' match=1') for l in values) and all(l.endswith(' q=1') for l in pins)
    return {'writes':values,'ff_q':pins,'tracks_input':ok}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dense',type=Path)
    dense = parser.parse_args().dense.resolve()
    here = Path(__file__).resolve().parent
    out = Path(tempfile.mkdtemp(dir=dense,prefix='fresh-bit0-'))
    result = {'status':'INCOMPLETE'}
    print('Output:',out,flush=True)
    try:
        tb, fixture = here/'tb_stream.sv', dense.parent/'fixture.svh'
        glbl = Path(os.environ['XILINX_VIVADO'])/'data/verilog/src/glbl.v'
        probe = (here/'probe_weight_write.tcl').read_text()
        result['source_sha256'] = {p.name:sha(p) for p in (dense.parent/'core.v',tb,fixture)}
        for mode in ('A','B'):
            result[mode] = run_case(mode,out,dense,tb,fixture,glbl,probe)
            print(mode,result[mode],flush=True)
        result['status'] = 'COMPLETED'
    except (OSError,ValueError,KeyError,subprocess.CalledProcessError) as exc:
        result['error'] = str(exc)
    (out/'report.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))
    return 0 if result['status']=='COMPLETED' else 2


if __name__=='__main__':
    raise SystemExit(main())
