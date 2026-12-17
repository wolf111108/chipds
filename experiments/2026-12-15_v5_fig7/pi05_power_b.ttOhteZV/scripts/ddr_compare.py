"""Check rates and provenance after report_power, then compare dynamic power."""
import csv
import json
import math
import re
import sys
from pathlib import Path
import measure

def read_ports(path):
    rows = {}
    for line in path.read_text().splitlines():
        m = re.match(r'^(ddr3_\S+):\s+static probability = (\S+) \((.)\)\s+signal rate = (\S+) \((.)\)', line)
        if m:
            name, prob, sp, rate, sr = m.groups()
            rows[name] = (float(prob), sp, float(rate), sr)
    return rows

def metrics(directory, report):
    data = measure.get_power(directory, report)
    text = (directory/'power.rpt').read_text()
    for name, item in [('phy_w','ddr_phy_top0'), ('io_w','I/O')]:
        data[name] = float(re.search(r'(?m)^\|\s*'+item+r'\s*\|\s*([\d.]+)', text)[1])
    data['dynamic_uj'] = round(data['dynamic_w'] * duration_ns / 1000, 8)
    for k in ('static_w','total_w'):
        data.pop(k, None)
    (directory/'result.json').write_text(json.dumps(data, indent=2)+'\n')
    return data

def close(a,b):
    return math.isclose(a,b,rel_tol=1e-5,abs_tol=1e-6)

def audit(before, after):
    requested = {pin:(float(p),float(r)) for pin,r,p in
                 (line.split() for line in Path('ddr_rates.txt').read_text().splitlines())}
    failures = []
    with open('pin_audit.csv','w',newline='') as f:
        w = csv.writer(f)
        w.writerow('pin before_p1 before_src_p before_rate before_src_r expected_p1 expected_rate after_p1 after_src_p after_rate after_src_r status'.split())
        for pin in sorted(before.keys() | after.keys() | requested.keys()):
            a, b = before.get(pin), after.get(pin)
            if a and b and pin in requested and 'S' not in (a[1],a[3]):
                p,r = requested[pin]
                ok = b[1] == b[3] == 'A' and close(p,b[0]) and close(r,b[2])
                status = 'applied' if ok else 'mismatch'
            else:
                ok = a == b and a is not None
                status = 'preserved' if ok else 'changed'
            w.writerow([pin,*(a or ['']*4),*requested.get(pin,('','')),*(b or ['']*4),status])
            if not ok:
                failures.append(pin)
    return failures

if __name__ == '__main__':
    scratch = Path(sys.argv[1])
    duration_ns = json.loads(Path('ddr_check.json').read_text())['duration_100fs']['job']/10000
    measure.check(duration_ns == 1745, 'unexpected K16 duration')
    old, new = Path('baseline'), Path('annotated')
    a = metrics(old,scratch/'before.rpt')
    b = metrics(new,scratch/'after.rpt')
    before, after = [read_ports(p/'ports.rpt') for p in (old,new)]
    failures = audit(before, after)
    with open('comparison.csv','w',newline='') as f:
        w = csv.writer(f)
        w.writerow(['metric','baseline','annotated','delta'])
        for key in 'dynamic_w dynamic_uj io_w memory_w phy_w system_w core_w reader_w writer_w match_pct ddr_io_sim_pct confidence'.split():
            w.writerow([key,a[key],b[key],round(b[key]-a[key],8) if isinstance(a[key],(int,float)) else ''])
    print(Path('comparison.csv').read_text())
    measure.check(not failures, f'port mismatches: {failures}')
    measure.check(len(before)==len(after)==116, 'missing DDR ports')
    measure.check(a['matched']==b['matched'] and a['nets']==b['nets'], 'SAIF count changed')
    print('DDR_AUDIT_PASS')
