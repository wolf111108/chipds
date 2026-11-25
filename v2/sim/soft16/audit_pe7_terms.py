"""Offline audit for the first 720 dense retirement events captured by check_pe7.py."""
import argparse
import csv
import itertools
import json
from pathlib import Path

from check_pe7 import reference, signed


def audit(trace):
    dense = trace.parent.parent
    ref, golden = reference(dense)
    report = json.loads(trace.with_name('report.json').read_text())
    with trace.open() as f:
        records = list(csv.DictReader(f))
    if len(records) != len(ref) or report['valid_events'] != len(ref):
        raise ValueError('expected exactly 720 valid events and CSV rows')
    term_error = write_error = gaps = bad_terms = bad_writes = gap_count = 0
    prev = 0
    samples = []
    with (dense/'weight.mem').open() as weights:
        for i, (record, (a, d, w, term)) in enumerate(zip(records, ref)):
            def n(key):
                return int(record[key])
            if (n('event'), n('ia8'), n('digit'), n('w4'), n('term_ref')) != (i,a,d,w,term):
                raise ValueError(f'trace and operands disagree at event {i}')
            neighbor = signed((int(weights.readline(),16) >> 4) & 15, 4)
            before, after, delta, pin = map(n, ('acc_before','acc_after','delta','term_pin'))
            if after-before != delta:
                raise ValueError(f'inconsistent delta or signed wrap at event {i}')
            gaps += before-prev
            gap_count += before != prev
            prev = after
            term_error += pin-term
            write_error += delta-pin
            bad_terms += pin != term
            bad_writes += delta != pin
            pred = dict(reference=term, clear_bit0=d*(w & ~1),
                        ch1_magnitude=d*(-1 if w < 0 else 1)*abs(neighbor),
                        minus_one_only=d*(-2 if w == -1 else w))
            samples.append((dict(event=i,digit=d,w0=w,w1=neighbor,pin=pin),pred))
    final = report['pre_shift_acc']
    if golden != report['golden'] or final-golden != term_error+write_error+gaps+final-prev:
        raise ValueError('error accounting does not close')
    models = {}
    for name in samples[0][1]:
        failures = [dict(s,predicted=p[name]) for s,p in samples if p[name]!=s['pin']]
        models[name] = dict(matches=len(samples)-len(failures), total=len(samples),
                            first_counterexample=next(iter(failures),None))
    pairs = {}
    for left,right in itertools.combinations(models,2):
        diff = [(s,p) for s,p in samples if p[left]!=p[right]]
        pairs[f'{left} vs {right}'] = dict(
            informative=len(diff), left_hits=sum(s['pin']==p[left] for s,p in diff),
            right_hits=sum(s['pin']==p[right] for s,p in diff),
            neither=sum(s['pin'] not in (p[left],p[right]) for s,p in diff),
            examples=[dict(s,**{left:p[left],right:p[right]}) for s,p in diff[:3]])
    return dict(events=len(samples), golden=golden, pre_shift_acc=final, final_error=final-golden,
                term_error=term_error,term_mismatches=bad_terms,write_error=write_error,
                write_mismatches=bad_writes,initial_and_interevent_error=gaps,
                initial_and_interevent_mismatches=gap_count,after_last_error=final-prev,
                models=models, informative_pairs=pairs)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('trace', type=Path, help='dense/pe7-check-*/trace.csv from the target run')
    args = parser.parse_args()
    print(json.dumps(audit(args.trace.resolve()),indent=2))
