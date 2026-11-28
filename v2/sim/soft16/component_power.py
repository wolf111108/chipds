"""Map inclusive Vivado hierarchy watts to disjoint functional groups (row64)."""
import csv
import re

# Expected instance counts in the frozen 8x256 implementation.
INSTANCES = {
    'pe': ('u_v2_pe_array', 1), 'front': ('u_mm_tile_frontend', 1),
    'ia': ('u_mm_tile_ram_act', 16), 'weight': ('u_mm_tile_ram_weight', 8),
    'drain': ('u_row_drain', 1), 'dequant': ('u_dequant', 64),
}


def hierarchy(report):
    found = {key: [] for key in INSTANCES}
    for line in report.splitlines():
        fields = [field.strip() for field in line.strip().strip('|').split('|')]
        if len(fields) != 2:
            continue
        label = fields[0].split(' (')[0].strip()
        for key, (instance, _) in INSTANCES.items():
            if re.search(r'(?:^|[./\s])' + instance + '$', label):
                value = fields[1]
                found[key].append(float(value) if re.fullmatch(r'\d+(?:\.\d+)?', value) else None)
    result = {}
    reasons = []
    for key, values in found.items():
        expected = INSTANCES[key][1]
        if len(values) == expected and None not in values:
            result[key] = sum(values)
        else:
            reasons.append(f'{key}: {len(values)}/{expected} rows, {values.count(None)} unresolved values')
    return result, reasons


def components(report, total):
    value, notes = hierarchy(report)

    def difference(parent, children):
        if parent is None or any(child not in value for child in children):
            return None
        watts = parent - sum(value[c] for c in children)
        if watts < -1e-10:
            notes.append(f'negative residual for {children}; check precision and hierarchy')
            return None
        return max(0, watts)

    groups = {
        'PE array': value.get('pe'),
        'IA buffer': value.get('ia'),
        'Weight buffer': value.get('weight'),
        'Sparse frontend and operand control': difference(value.get('front'), ('ia','weight')),
        'Dequantizers': value.get('dequant'),
        'Output drain and FIFO': difference(value.get('drain'), ('dequant',)),
        'Control, clocks and other residual': difference(total, ('pe','front','drain')),
    }
    groups['Core dynamic total'] = total
    return groups, notes


def write_components(area, rows):
    modes = {}
    notes = []
    for row in rows:
        mode = row['mode']
        report = (area/mode/'power_hier.rpt').read_text()
        groups, messages = components(report, row['core_dynamic_w'])
        notes.extend(f'{mode}: {msg}' for msg in messages)
        modes[mode] = (groups, row)
    with (area/'component_power.csv').open('w', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(['component','dense_mW','dense_percent','dense_uJ',
                         'skip_mW','skip_percent','skip_uJ','saved_uJ'])
        for name in modes['dense'][0]:
            fields = []
            energies = []
            for mode in ('dense','skip'):
                groups, row = modes[mode]
                w = groups[name]
                if w is None:
                    fields.extend([None]*3)
                    continue
                energy = w * 1000 * row['latency_ms']
                fields.extend([w*1000, 100*w/row['core_dynamic_w'], energy])
                energies.append(energy)
            writer.writerow([name, *fields, energies[0]-energies[1] if len(energies)==2 else None])
    status = '\n'.join(notes) if notes else 'All requested hierarchy rows resolved.'
    (area/'component_status.txt').write_text(status+'\n')
    print(status)


if __name__ == '__main__':
    import argparse
    from pathlib import Path

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('area', type=Path, help='bare-core result directory containing power.csv')
    area = parser.parse_args().area
    with (area/'power.csv').open() as stream:
        rows = list(csv.DictReader(stream))
    if [r['mode'] for r in rows] != ['dense','skip']:
        raise ValueError('expected one dense and one skip result')
    for row in rows:
        for key in ('core_dynamic_w','latency_ms'):
            row[key] = float(row[key])
    write_components(area, rows)
