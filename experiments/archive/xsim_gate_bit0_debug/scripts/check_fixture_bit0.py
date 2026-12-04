"""Fresh XSim snapshots for the dense two-tile soft16/L64 fixture bit-0 check."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import sys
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
    if mode in ('C','D'):
        # The driver loads operands on falling edges. C establishes the dynamic
        # binding after reset. D samples the settled driver and applies a literal.
        if mode == 'C':
            replacement = 'initial begin wait (rst == 0); #1; force ' + PIN + ' = weight_data[0]; end'
        else:
            replacement = ("initial begin forever begin\n"
                           "  case (weight_data[0])\n" +
                           ''.join(f"    1'b{x}: force {PIN} = 1'b{x};\n" for x in '01xz') +
                           "  endcase\n  @(negedge clk); #0;\nend end")
        fixture = fixture.replace(BIND, replacement)
        # Include even weights and keep every address, to verify both directions.
        probe = probe.replace('set targets {4 9 13 14 19}',
                              'set targets {}\nfor {set i 0} {$i < 20} {incr i} {lappend targets $i}')
    if mode != 'B':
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
    snapshot = 'bw_gate' if mode in ('C','D') else 'bit0_' + mode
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
    complete = 'WRITE_PROBE_COMPLETE' if mode != 'B' else 'LITERAL_COMPLETE'
    if marker not in lines or complete not in lines:
        raise ValueError(f'{mode}: missing build marker or completion in {log}')
    if mode == 'B':
        values = [l for l in lines if l.startswith('LITERAL ')]
        if len(values) != 3:
            raise ValueError('incomplete literal observations')
        return {'rows':values,'tracks_literal': values == [f'LITERAL want={n} q={n} dut={n}' for n in (0,1,0)]}
    values = [l for l in lines if l.startswith('WRITE ')]
    pins = [l for l in lines if l.startswith('DYNAMIC ')]
    count = 5 if mode == 'A' else 20
    if len(pins) != count or len(values) != count:
        raise ValueError('incomplete dynamic observations')
    ok = True
    bits = []
    for pin, write in zip(pins, values):
        q = dict(item.split('=') for item in pin.split()[1:])
        w = dict(item.split('=') for item in write.split()[1:])
        bits.append(w['expected'][-1])
        ok &= q['k'] == w['k'] and q['q'] == bits[-1] and w['match'] == '1'
    if mode in ('C','D') and not all(edge in ''.join(bits) for edge in ('01','10')):
        raise ValueError('input did not exercise both bit transitions')
    return {'writes':values,'ff_q':pins,'tracks_input':bool(ok)}


def verify_snapshot(work, here):
    # check_pe7 creates its own report and validates every retired product.
    result = {}
    with (work/'pe-check.log').open('w') as log:
        rc = subprocess.run([sys.executable,str(here/'check_pe7.py'),str(work)],
                            stdout=log,stderr=subprocess.STDOUT).returncode
    if rc not in (0,1):
        raise ValueError(f'PE probe incomplete: {work}/pe-check.log')
    pe_report, = work.glob('pe7-check-*/report.json')
    pe = json.loads(pe_report.read_text())
    result['pe'] = {k:pe[k] for k in ('status','valid_events','golden','pre_shift_acc')}
    if rc:
        return result
    skip_issues = 0
    with (work/'act.mem').open() as acts:
        for _ in range(2*720):
            word = int(acts.readline(),16)
            active = 0
            for row in range(8):
                a = (word >> (8*row)) & 255
                mag = (a ^ 255) if a >= 128 else a
                for plane in range(4):
                    if ((mag >> (2*plane)) & 3) or (plane == 0 and a >= 128):
                        active |= 1 << plane
            skip_issues += bin(active).count('1')
    (work/'full.tcl').write_text('run all\nquit\n')
    for skip, count in enumerate((5760,skip_issues)):
        name = 'skip' if skip else 'dense'
        log_path = work/(name+'.log')
        with log_path.open('w') as log:
            rc = subprocess.run(['xsim','bw_gate','-tclbatch','full.tcl','-testplusarg','tiles=2',
                                 '-testplusarg',f'skip={skip}','-testplusarg',f'issues={count}',
                                 '-testplusarg','gbps=16'],cwd=work,stdin=subprocess.DEVNULL,
                                stdout=log,stderr=subprocess.STDOUT).returncode
        lines = log_path.read_text(errors='replace').splitlines()
        result[name] = 'PASS' if rc == 0 and 'BW_PASS' in lines else 'FAILED'
        if result[name] != 'PASS':
            break
        shutil.copyfile(work/'metrics.txt',work/(name+'-metrics.txt'))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dense',type=Path)
    parser.add_argument('--verify-fix', action='store_true', help='test delayed binding then literal fallback, with full scoreboards')
    args = parser.parse_args()
    dense = args.dense.resolve()
    here = Path(__file__).resolve().parent
    out = Path(tempfile.mkdtemp(dir=dense,prefix='fresh-bit0-'))
    result = {'status':'INCOMPLETE'}
    print('Output:',out,flush=True)
    try:
        tb, fixture = here/'tb_stream.sv', dense.parent/'fixture.svh'
        glbl = Path(os.environ['XILINX_VIVADO'])/'data/verilog/src/glbl.v'
        probe = (here/'probe_weight_write.tcl').read_text()
        result['source_sha256'] = {p.name:sha(p) for p in (dense.parent/'core.v',tb,fixture)}
        for mode in (('C','D') if args.verify_fix else ('A','B')):
            result[mode] = run_case(mode,out,dense,tb,fixture,glbl,probe)
            print(mode,result[mode],flush=True)
            if args.verify_fix and result[mode]['tracks_input']:
                checks = verify_snapshot(out/mode, here)
                result[mode]['checks'] = checks
                if checks.get('skip') == 'PASS':
                    result['verified_mode'] = mode
                    break
        result['status'] = ('VERIFIED' if 'verified_mode' in result else 'FAILED') if args.verify_fix else 'COMPLETED'
    except (OSError,ValueError,KeyError,subprocess.CalledProcessError) as exc:
        result['error'] = str(exc)
    (out/'report.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))
    return {'COMPLETED':0,'VERIFIED':0,'FAILED':1,'INCOMPLETE':2}[result['status']]


if __name__=='__main__':
    raise SystemExit(main())
