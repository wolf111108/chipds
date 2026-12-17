"""Observe both drivers at the VC709 DDR3 pads. All time counters use 100 fs."""
import csv
import json
import re
import sys
from collections import Counter
from pathlib import Path

PADS = [f'ddr3_{bus}[{i}]' for bus, size in
        [('dq', 64), ('dqs_p', 8), ('dqs_n', 8), ('dm', 8)] for i in range(size)]
PHY = 'dut.memory.u_mig_j1_mig.u_memc_ui_top_axi.mem_intfc0.ddr_phy_top0.u_ddr_mc_phy_wrapper'


def check(ok, msg):
    if not ok:
        raise ValueError(msg)


def prepare(tb, gate):
    text = Path(tb).read_text()
    for a, b in [('            $toggle_start();', '            io_begin();\n            $toggle_start();'),
                 ('            $toggle_stop();', '            $toggle_stop();\n            io_sample("D");'),
                 ('    $toggle_report(', '    io_end();\n    $toggle_report('),
                 ('endmodule', '`include "ddr_io.svh"\nendmodule')]:
        check(text.count(a) == 1, a)
        text = text.replace(a, b)
    check('`timescale 1ps/100fs' in text, 'unexpected testbench precision')
    Path('io_tb.sv').write_text(text)
    # Bind to the actual tri-state controls by matching pad names in the FAST netlist.
    taps = {}
    for name, body in re.findall(r'\\(\S+\.u_(?:iobuf_dq|iobuf_dqs|dm_obuf))\s+\((.*?)\);',
                                 Path(gate).read_text(), re.S):
        pins = dict(re.findall(r'\.(\w+)\(([^)]+)\)', body))
        for pad, ctrl in [('O', 'T'), ('IO', 'T' if 'T' in pins else 'TM'), ('IOB', 'TS')]:
            pin = pins.get(pad)
            if pin in PADS:
                check(pin not in taps and ctrl in pins, name)
                taps[pin] = f'{PHY}.\\{name} .{ctrl}'
    check(set(taps) == set(PADS), set(PADS)-set(taps))
    Path('ddr_taps.svh').write_text(''.join(
        f'assign io_tristate[{i}] = {taps[p]};\n' for i, p in enumerate(PADS)))


def events(path):
    # VCS may schedule several updates at the same simulation time. Only the
    # settled snapshot has nonzero duration. Never count a delta-cycle glitch.
    previous = -1
    markers = ''
    for line in Path(path).open():
        tag, time, *values = line.lower().split()
        t = int(time)
        check(t >= previous and len(values) == 3 and all(re.fullmatch('[01xz]{88}', v)
              for v in values), line)
        if t != previous and previous >= 0:
            yield previous, markers, state
            markers = ''
        if tag != 'e':
            markers += tag
        previous, state = t, list(zip(*(v[::-1] for v in values)))
    check(previous >= 0, 'no samples')
    yield previous, markers, state


def classify(value, tri, rd):
    if (tri, rd) == ('0', '1'):
        return 'conflict'
    if tri not in '01' or rd not in '01':
        return 'unknown_oe'
    if tri == '1' and rd == '0':
        return 'idle' if value == 'z' else 'undriven'
    return 'read' if rd == '1' else 'write'


def analyze(path):
    phase = None
    windows = {}
    stats = {}
    previous = None
    last = None
    for t, marks, state in events(path):
        if phase:
            for i, v in enumerate(last):
                s = stats[phase][i]
                dt = t - last_t
                mode = classify(*v)
                s[mode] += dt
                s['t'+v[0]] += dt
                if mode in ('read', 'write'):
                    if v[0] in '01':
                        s[mode+v[0]] += dt
                        if previous and classify(*previous[i]) == mode and previous[i][0] == str(1-int(v[0])):
                            s[mode+'_tc'] += 1
                    else:
                        s['invalid_drive'] += dt
                if previous and v[1] in '01' and previous[i][1] in '01' and v[1] != previous[i][1]:
                    s['tri_tc'] += 1
            previous = last
        if marks:
            check(marks == {None:'b', 'job':'d', 'tail':'f'}.get(phase), marks)
            if phase:
                windows[phase] = t - start
            phase = {'b':'job', 'd':'tail', 'f':'end'}[marks]
            start = t
            previous = None
            stats[phase] = [Counter() for p in PADS]
        last_t, last = t, state
    check(phase == 'end' and min(windows.values()) > 0, 'window markers')
    return windows, stats


def export(path, saif):
    windows, stats = analyze(path)
    with open(saif) as f:
        head = f.read(2048)
    check('(TIMESCALE 1 ns)' in head and
          abs(float(re.search(r'\(DURATION ([0-9.]+)\)', head)[1])*10000-windows['job']) < 1,
          'SAIF vs DDR window mismatch')
    fields = 't0 t1 tx tz read write idle read0 read1 write0 write1 read_tc write_tc tri_tc conflict unknown_oe invalid_drive undriven'.split()
    rows, constraints, problems = [], [], []
    for phase, duration in windows.items():
        for pin, s in zip(PADS, stats[phase]):
            check(sum(s['t'+v] for v in '01xz') == duration, pin)
            tc = s['read_tc'] + s['write_tc']
            known = s['t0'] + s['t1']
            # Conditional P(1) on driven time. T remains a separate signal.
            p1 = s['t1']/known if known else None
            rate = tc * 1e7 / duration
            rows.append([phase, pin, duration, *(s[k] for k in fields), rate, p1])
            if any(s[k] for k in ('conflict','unknown_oe','invalid_drive','undriven','tx')):
                problems.append([phase, pin, dict(s)])
            elif phase == 'job' and known:
                constraints.append(f'{pin} {rate:.10g} {p1:.10g}\n')
    with open('ddr_activity.csv','w',newline='') as f:
        w = csv.writer(f)
        w.writerow(['phase','pin','duration_100fs',*(k if k.endswith('_tc') else k+'_100fs'
                     for k in fields),'signal_rate_mtrs','p1_driven'])
        w.writerows(rows)
    Path('ddr_check.json').write_text(json.dumps(dict(duration_100fs=windows, problems=problems,
          constrained=len(constraints)), indent=2)+'\n')
    check(not problems, 'invalid bus activity, inspect ddr_check.json')
    check(len(constraints) == 88 and all(s['read'] and s['write'] for s in stats['job'][:80]),
          'incomplete K16 smoke pin coverage')
    Path('ddr_rates.txt').write_text(''.join(constraints))


if __name__ == '__main__':
    {'prepare': prepare, 'export': export}[sys.argv[1]](*sys.argv[2:])
