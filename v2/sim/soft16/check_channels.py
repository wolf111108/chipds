"""Check bank-0 writes (all 256 W4 channels) and the first 64-lane dense output."""
import argparse
import csv
import json
import subprocess
import tempfile
from pathlib import Path

TB = '/tb_bw/'
DUT = TB + 'core/u_dut/'
PORTS = {TB + k: n for k, n in (
    ('clk',1), ('act_we',1), ('tile_bank',1), ('tile_addr',10), ('weight_data',1024),
    ('out_valid',1), ('out_row',3), ('out_col',8), ('out_last',1),
    ('out_lane_mask',64), ('out_acc_vec',2048), ('out_fp32_vec',2048))}
PORTS.update({DUT+k:n for k,n in (
    ('weight_we',1), ('weight_bank',1), ('weight_addr',12), ('weight_data',1024))})


def snapshot(dense, explicit):
    if explicit:
        path = explicit.resolve()
    else:
        choices = []
        for report in dense.glob('fresh-bit0-*/report.json'):
            mode = json.loads(report.read_text()).get('C', {})
            if mode.get('tracks_input') and (report.parent/'C/xsim.dir/bw_gate').is_dir():
                choices.append(report)
        if not choices:
            raise ValueError('no completed C write check; supply --snapshot /path/to/C')
        path = max(choices, key=lambda r:r.stat().st_mtime).parent/'C'
    if not (path/'xsim.dir/bw_gate').is_dir():
        raise ValueError(f'missing bw_gate in {path}')
    return path


def capture(work, out):
    # Use complete VCD vectors, independent of get_value display truncation.
    script = ['set signals {}']
    for port in PORTS:
        script += [f'set obj [get_objects {{{port}}}]',
                   f'if {{[llength $obj] != 1}} {{error "unresolved {port}"}}',
                   'lappend signals [lindex $obj 0]']
    vcd = out/'channels.vcd'
    script += ['open_vcd $::env(CHANNEL_CHECK_VCD)', 'log_vcd $signals',
               'run 11207 ns', 'close_vcd', 'puts CHANNEL_CAPTURE_DONE', 'quit']
    tcl = out/'capture.tcl'
    tcl.write_text('\n'.join(script)+'\n')
    import os
    cmd = ['xsim','bw_gate','-wdb',str(out/'channels.wdb'),'-log',str(out/'xsim.log'),
           '-tclbatch',str(tcl)]
    for arg in ('tiles=2','skip=0','issues=5760','gbps=16'):
        cmd.extend(['-testplusarg',arg])
    with (out/'console.log').open('w') as log:
        subprocess.run(cmd,cwd=work,env=dict(os.environ,CHANNEL_CHECK_VCD=str(vcd)),
                       stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT,check=True)
    if 'CHANNEL_CAPTURE_DONE' not in (out/'xsim.log').read_text(errors='replace').splitlines():
        raise ValueError('incomplete capture; inspect xsim.log')
    return vcd


def event_groups(stream):
    time = 0
    changes = {}
    for line in stream:
        s = line.strip()
        if s.startswith('#'):
            yield time, changes
            time, changes = int(s[1:]), {}
        elif s.startswith(('b','B')):
            bits, ident = s[1:].split()
            changes[ident] = bits.lower()
        elif s and s[0] in '01xzXZ':
            changes[s[1:]] = s[0].lower()
    yield time, changes


def header(stream):
    scope, ids = [], {}
    for line in stream:
        p = line.split()
        if not p: continue
        if p[0]=='$scope': scope.append(p[2])
        elif p[0]=='$upscope': scope.pop()
        elif p[0]=='$var':
            key = '/'+'/'.join(scope+[p[4].lstrip('\\')])
            if key in PORTS:
                if int(p[2]) != PORTS[key] or key in ids:
                    raise ValueError(f'ambiguous signal or unexpected width: {line}')
                ids[key] = p[3]
        elif p[0]=='$enddefinitions': break
    if ids.keys() != PORTS.keys():
        raise ValueError(f'missing signals: {sorted(PORTS.keys()-ids.keys())}')
    return ids


def analyze(work, vcd, out):
    with (work/'weight.mem').open() as f:
        weights = [int(next(f),16) for _ in range(720)]
    with (work/'plane.mem').open() as f:
        gold = [int(x,16) for x in next(f).split()]
    if len(gold)!=2: raise ValueError('invalid plane.mem beat 0')
    stats = [dict(channel=c, bad_writes=0, unknown_writes=0, differing_bits=0,
                  first_address=None, expected=None, actual=None) for c in range(256)]
    state, count = {}, 0
    def bits(path):
        v = state.get(ids[path], 'x')
        return v.rjust(PORTS[path], v[0] if v[0] in 'xz' else '0')
    def num(path):
        return int(bits(path),2)
    def read_write():
        nonlocal count
        if bits(TB+'act_we') != '1' or bits(TB+'tile_bank') != '0': return
        k = num(TB+'tile_addr')
        if k != count or k >= len(weights):
            raise ValueError(f'bank-0 write order: expected {count}, got {k}')
        if num(TB+'weight_data') != weights[k]:
            raise ValueError(f'TB/file weight disagreement at {k}')
        if (num(DUT+'weight_we'),num(DUT+'weight_bank'),num(DUT+'weight_addr')) != (1,0,k):
            raise ValueError(f'DUT write control disagreement at {k}')
        bus = bits(DUT+'weight_data')[::-1]
        for c, stat in enumerate(stats):
            got = bus[4*c:4*c+4][::-1]
            want = (weights[k] >> (4*c)) & 15
            if got == format(want,'04b'): continue
            stat['bad_writes'] += 1
            if any(b in 'xz' for b in got): stat['unknown_writes'] += 1
            else: stat['differing_bits'] |= int(got,2)^want
            if stat['first_address'] is None:
                stat.update(first_address=k, expected=format(want,'04b'), actual=got)
        count += 1
    with vcd.open() as f:
        ids = header(f)
        clk = ids[TB+'clk']
        for time, changes in event_groups(f):
            if state.get(clk)=='0' and changes.get(clk)=='1':
                read_write()
                if bits(TB+'out_valid')=='1': break
            state.update(changes)
        # The standard short capture ends on the stable interval immediately
        # preceding the first scoreboard edge (11207.5 ns).
        if bits(TB+'out_valid')!='1' or count!=720:
            raise ValueError(f'missing first valid output or bank-0 writes ({count}/720)')
    meta = {k:bits(TB+k) for k in ('out_row','out_col','out_lane_mask','out_last')}
    meta_ok = list(meta.values()) == ['111','00000000','1'*64,'0']
    outputs = []
    buses = [bits(TB+k)[::-1] for k in ('out_acc_vec','out_fp32_vec')]
    for lane in range(64):
        row = dict(lane=lane,channel=lane*4)
        for key, g, bus in zip(('acc','fp32'),gold,buses):
            raw = bus[32*lane:32*(lane+1)][::-1]
            exp = (g >> (32*lane)) & 0xffffffff
            row[key+'_expected'] = f'{exp:08x}'
            row[key+'_actual'] = raw if any(c in 'xz' for c in raw) else f'{int(raw,2):08x}'
            row[key+'_match'] = raw == format(exp,'032b')
        outputs.append(row)
    for filename, rows in [('write_channels.csv',stats),('beat0_lanes.csv',outputs)]:
        with (out/filename).open('w',newline='') as f:
            w = csv.DictWriter(f,fieldnames=list(rows[0]))
            w.writeheader()
            w.writerows(rows)
    bad = [s['channel'] for s in stats if s['bad_writes']]
    acc = [r['lane'] for r in outputs if not r['acc_match']]
    fp = [r['lane'] for r in outputs if not r['fp32_match']]
    return dict(status='DIFFERENCES' if bad or acc or fp or not meta_ok else 'MATCH',
                writes_checked=count, bad_write_channels=bad, bad_acc_lanes=acc,
                bad_fp32_lanes=fp, metadata_ok=meta_ok, metadata=meta)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('dense',type=Path)
    p.add_argument('--snapshot',type=Path,help='explicit C directory containing xsim.dir')
    args = p.parse_args()
    dense = args.dense.resolve()
    out = Path(tempfile.mkdtemp(prefix='channels-',dir=dense))
    print('Output:',out,flush=True)
    report = {}
    try:
        work = snapshot(dense,args.snapshot)
        print('Snapshot:',work,flush=True)
        report['snapshot'] = str(work)
        report.update(analyze(work,capture(work,out),out))
    except (OSError, ValueError, StopIteration, subprocess.CalledProcessError) as e:
        report.update(status='INCOMPLETE',error=str(e))
    result=json.dumps(report,indent=2)
    (out/'report.json').write_text(result+'\n')
    print(result)
    return {'MATCH':0,'DIFFERENCES':1,'INCOMPLETE':2}[report['status']]


if __name__=='__main__':
    raise SystemExit(main())
