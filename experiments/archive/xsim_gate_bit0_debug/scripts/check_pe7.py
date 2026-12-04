#!/usr/bin/env python3
"""Diagnose tile 0, plane 0, PE[7,0] of the routed soft16-L64 dense BG50 snapshot."""
import argparse
import bisect
import csv
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path


# Select literal leaf names from the small local scope, including Vivado's
# escaped identifiers. Avoid global recursive queries and wildcard expansion.
TCL = r'''
proc pick {items leaf} {
    set hits {}
    foreach obj $items {
        set tail [lindex [split [string trim $obj] /] end]
        if {[string trimleft $tail "\\"] eq $leaf} { lappend hits $obj }
    }
    if {[llength $hits] != 1} {error "cannot resolve $leaf in [current_scope]; matched $hits"}
    return [lindex $hits 0]
}
current_scope /tb_bw/core/u_dut/u_v2_pe_array
current_scope [pick [get_scopes *] {g_pair[3].g_pack[0].u_cluster}]
current_scope [pick [get_scopes *] {g_row_acc[1].g_col_acc[0].u_acc}]
set ports [get_objects *]
set signals {}
foreach name {{g_pair[3].g_pack[0].local_sums} {partial_q_reg[15]_0} {partial_q_reg[15]_2} Q} {
    lappend signals [pick $ports $name]
}
current_scope [pick [get_scopes *] {partial_q_reg[0]}]
foreach pin {C CE R Q} {lappend signals [pick [get_objects *] $pin]}
puts "CHECK_SIGNALS $signals"
open_vcd $::env(PE_CHECK_VCD)
log_vcd $signals
run 11207 ns
close_vcd
puts CHECK_CAPTURE_COMPLETE
quit
'''

SUM = 'g_pair[3].g_pack[0].local_sums'
SHIFT = 'partial_q_reg[15]_0'
VALID = 'partial_q_reg[15]_2'
PORTS = {SUM: 16, SHIFT: 1, VALID: 1, 'Q': 7}
FF = 'partial_q_reg[0]'
ACC = ('g_pair[3].g_pack[0].u_cluster', 'g_row_acc[1].g_col_acc[0].u_acc')


def signed(value, width):
    sign = 1 << (width - 1)
    return (value ^ sign) - sign


def reference(folder):
    with (folder / 'act.mem').open() as af, (folder / 'weight.mem').open() as wf:
        rows = []
        for k in range(720):
            a = signed((int(af.readline(), 16) >> 56) & 255, 8)
            w = signed(int(wf.readline(), 16) & 15, 4)
            digit = -(((~a) & 3) + 1) if a < 0 else a & 3
            rows.append((a, digit, w, digit * w))
    with (folder / 'plane.mem').open() as gf:
        golden = signed(int(gf.readline().split()[0], 16) & 0xffffffff, 32)
    total = sum(r[3] for r in rows)
    if total != golden:
        raise ValueError(f'input reference {total} differs from plane.mem {golden}')
    return rows, golden


def waveform(path):
    scopes, ids, widths, changes = [], {}, {}, {}
    t = 0
    with path.open() as stream:
        for line in stream:
            parts = line.split()
            if not parts:
                continue
            if parts[0] == '$scope':
                scopes.append(parts[2].lstrip('\\'))
            elif parts[0] == '$upscope':
                scopes.pop()
            elif parts[0] == '$var':
                width, ident, name = int(parts[2]), parts[3], parts[4].lstrip('\\')
                if tuple(scopes[-2:]) == ACC and name in PORTS:
                    key, expected = name, PORTS[name]
                elif tuple(scopes[-3:]) == (*ACC, FF) and name in ('C','CE','R','Q'):
                    key, expected = 'ff_' + name, 1
                else:
                    continue
                if width != expected or key in ids:
                    raise ValueError(f'unexpected mapping {key}: {line.strip()}')
                ids[key], widths[ident] = ident, width
                changes.setdefault(ident, ([], []))
            elif parts[0] == '$enddefinitions':
                break
        missing = (set(PORTS) | {'ff_C','ff_CE','ff_R','ff_Q'}) - ids.keys()
        if missing:
            raise ValueError(f'VCD missing {sorted(missing)}')
        for line in stream:
            s = line.strip()
            if s.startswith('#'):
                t = int(s[1:])
                continue
            if s[:1].lower() == 'b':
                val, ident = s[1:].split()
            elif s and s[0] in '01xzXZ':
                val, ident = s[0], s[1:]
            else:
                continue
            if ident in changes:
                times, values = changes[ident]
                times.append(t)
                values.append(None if re.search('[xz]', val, re.I) else int(val, 2))
    return {key: changes[ident] for key, ident in ids.items()}


def value(signal, time, after=False):
    times, vals = signal
    idx = (bisect.bisect_right if after else bisect.bisect_left)(times, time) - 1
    return vals[idx] if idx >= 0 else None


def compare(waves, rows, golden, out):
    clk = list(zip(*waves['ff_C']))
    fields = ['event','edge_vcd_ticks','sample_end_ticks','ia8','digit','w4',
              'term_ref','term_pin','acc_ref','acc_before','acc_after','delta','CE','R','finding']
    events = []
    anomalies = []
    expected = 0
    final = None
    for (edge, level), (end, next_level) in zip(clk, clk[1:]):
        if (level, next_level) != (1, 0):
            continue
        def pre(name):
            return value(waves[name], edge)
        shift, valid, ce, reset = map(pre, [SHIFT, VALID, 'ff_CE', 'ff_R'])
        before = pre(SUM)
        after = value(waves[SUM], end)
        if shift == 1 and events:
            final = before
            break
        if valid != 1:
            if events and (valid is None or after != before):
                anomalies.append({'edge':edge, 'reason':'unknown valid or ACC changed outside valid'})
            continue
        if shift != 0 or None in (before, after, ce, reset, pre('Q')):
            raise ValueError(f'unknown or ambiguous compute sample at tick {edge}')
        if pre('ff_Q') != (before & 1) or value(waves['ff_Q'], end) != (after & 1):
            raise ValueError(f'ACC bus disagrees with physical FF.Q[0] at {edge}')
        idx = len(events)
        if idx >= len(rows):
            anomalies.append({'edge':edge,'reason':'excess valid event'})
            continue
        a, digit, w, term = rows[idx]
        expected += term
        actual = signed(pre('Q'), 7)
        delta = signed((after-before) & 65535, 16)
        flags = []
        if idx == 0 and before != 0:
            flags.append('initial_acc')
        if reset or (not ce and actual != 0):
            flags.append('write_control')
        if actual != term:
            flags.append('term_or_issue_order')
        if delta != actual:
            flags.append('writeback_vs_term_pin')
        if signed(after,16) != expected:
            flags.append('partial_sum')
        events.append([idx,edge,end,a,digit,w,term,actual,expected,signed(before,16),
                       signed(after,16),delta,ce,reset,'|'.join(flags)])
    if final is None:
        raise ValueError('first shift after compute missing; incomplete trace')
    with (out/'trace.csv').open('w', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(fields)
        writer.writerows(events)
    first = next((dict(zip(fields,r)) for r in events if r[-1]), None)
    ok = len(events)==len(rows) and not anomalies and first is None and signed(final,16)==golden
    return dict(status='MATCH' if ok else 'DIVERGED', valid_events=len(events)+
                sum(a['reason']=='excess valid event' for a in anomalies), expected_events=len(rows),
                golden=golden, pre_shift_acc=signed(final,16), first_flagged_event=first,
                control_anomalies=anomalies, index_basis='zero-based dense retirement order, no observed K tag')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('dense', type=Path, help='existing dense directory with bw_gate snapshot and *.mem')
    p.add_argument('--vcd', type=Path, help='reuse a capture made by this script')
    args = p.parse_args()
    dense = args.dense.resolve()
    out = Path(tempfile.mkdtemp(prefix='pe7-check-', dir=dense))
    print(f'Output: {out}', flush=True)
    try:
        rows, golden = reference(dense)
        vcd = args.vcd
        if vcd is None:
            import os
            tcl = out/'probe.tcl'
            tcl.write_text(TCL)
            vcd = out/'pe.vcd'
            cmd = ['xsim','bw_gate','-wdb',str(out/'pe.wdb'),'-log',str(out/'xsim.log'),
                   '-tclbatch',str(tcl)]
            for arg in ('tiles=2','skip=0','issues=5760','gbps=16'):
                cmd.extend(['-testplusarg',arg])
            with (out/'console.log').open('w') as log:
                subprocess.run(cmd,cwd=dense,stdout=log,stderr=subprocess.STDOUT,
                               env=dict(os.environ,PE_CHECK_VCD=str(vcd)),check=True)
            if not any(line.strip()=='CHECK_CAPTURE_COMPLETE'
                       for line in (out/'xsim.log').read_text(errors='replace').splitlines()):
                raise ValueError('capture did not complete; inspect xsim.log')
        report = compare(waveform(vcd), rows, golden, out)
    except (OSError, ValueError, IndexError, subprocess.CalledProcessError) as error:
        report = dict(status='INCOMPLETE',error=str(error))
    result = json.dumps(report,indent=2)
    (out/'report.json').write_text(result+'\n')
    print(result)
    return {'MATCH':0,'DIVERGED':1,'INCOMPLETE':2}[report['status']]


if __name__ == '__main__':
    sys.exit(main())
