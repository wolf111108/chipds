"""Prepare matched Phase Q operands for the existing soft16 streaming scoreboard."""
import csv
import json
import math

import numpy as np

from measure import digest
from run import make_reference

P, C, K_MAX, LANES = 8, 256, 768, 64
OPERATORS = ('q_proj', 'k_proj', 'v_proj', 'qk', 'pv', 'o_proj', 'gate_proj', 'up_proj', 'down_proj')
ATTENTION = ('qk', 'pv')
LINEAR_GROUPS = {
    'qkv_proj': ('q_proj', 'k_proj', 'v_proj'),
    'o_proj': ('o_proj',),
    'gate_up_proj': ('gate_proj', 'up_proj'),
    'down_proj': ('down_proj',),
}
LINEARS = tuple(op for members in LINEAR_GROUPS.values() for op in members)


def read_manifest(source, selected=OPERATORS):
    manifest = json.loads((source / 'manifest.json').read_text())
    if (manifest['component'], manifest['sample_batch'], manifest['sample_head']) != ('expert', 0, 0):
        raise ValueError('Expected a Phase Q expert manifest from batch 0 / head 0')
    entries = [entry for entry in manifest['operators'] if entry['operator'] in selected]
    records = {entry['operator']: entry for entry in entries}
    if len(entries) != len(selected) or set(records) != set(selected):
        raise ValueError(f'Expected exactly one entry for each of {selected}')
    if {entry['flow_step'] for entry in records.values()} != {0} or len(
            {entry['generation_id'] for entry in records.values()}) != 1:
        raise ValueError('Samples must come from the same action chunk at denoising step 0')
    return manifest, records


def instances(entry):
    # Phase Q strips leading dimensions when saving the matrix. Replicate head 0
    # on the same core for single-batch attention, using the pre-slice LHS shape.
    shape = entry['lhs_shape']
    if shape[-2:] != [entry['m'], entry['k']] or min(shape) <= 0:
        raise ValueError(f"Invalid captured lhs_shape at {entry['operator']}: {shape}")
    prefix = shape[:-2]
    if entry['operator'] in ATTENTION:
        if len(prefix) == 2 and prefix[0] == 1:
            return prefix[1]
        raise ValueError(f'Expected batch-one [B,H,M,K] attention input, got {shape}')
    if math.prod(prefix) != 1:
        raise ValueError(f'Expected one linear input matrix, got {shape}')
    return 1


def load_capture(source, entry):
    name = entry['operator']
    path = source / entry['file']
    if digest(path) != entry['sha256']:
        raise ValueError(f'{path}: SHA256 differs from manifest')
    with np.load(path, allow_pickle=False) as data:
        a, b = data['a_mk'], data['b_kn']
        bits, bias, normal = int(data['rhs_bits']), data['bias_i32'], data['normal_i32']
    m, k, n = (entry[key] for key in ('m', 'k', 'n'))
    expected_bits = (4, 8) if name in ATTENTION else (4,)
    if (a.shape != (m, k) or b.shape != (k, n) or normal.shape != (m, n)
            or bias.shape != (n,) or a.dtype != np.int8 or b.dtype != np.int8
            or bias.dtype != np.int32 or normal.dtype != np.int32
            or bits not in expected_bits or bits != entry['rhs_bits']):
        raise ValueError(f'{path}: incompatible dimensions, dtype or precision')
    if bits == 4 and (b.min() < -8 or b.max() > 7):
        raise ValueError(f'{path}: invalid signed W4 codes')
    return a, b, bias, normal


def hex_rows(rows):
    return ''.join(row.tobytes().hex() + '\n' for row in rows[:, ::-1])


def weight_rows(w, c=C):
    raw = np.zeros((len(w), c), dtype=np.uint8)
    raw[:, :w.shape[1]] = w.view(np.uint8) & 15
    return hex_rows(raw[:, ::2] | (raw[:, 1::2] << 4))


def rhs_passes(rhs, bits, paired):
    if bits == 4:
        return [('w4', rhs)]
    low, high = (rhs & 15) - 8, rhs >> 4
    if paired:
        return [('low_high', np.concatenate((low, high), axis=1))]
    return [('low', low), ('high', high)]


def logical_partial(lhs, w32, which):
    partial = lhs.astype(np.int32) @ w32
    if which == 'w4':
        return partial
    if which == 'high':
        return 16 * partial
    if which == 'low_high':
        low, high = np.hsplit(partial, 2)
        partial = low + 16 * high
    # Each logical low nibble has an offset of -8, including in the paired layout.
    return partial + 8 * lhs.sum(axis=1, dtype=np.int32)[:, None]


def write_group(directory, a, b, bits, k, reconstructed, paired=False, p=P, c=C):
    m, full_k = a.shape
    n = b.shape[1]
    m_tiles = (m + p - 1) // p
    # Decoupled W and IA half-banks let IA ping-pong one M-tile at a time
    # while keeping the current RHS tile stationary across all M-tiles.
    reuse = m_tiles
    cols = c // 2 if paired else c
    tile = 0
    valid_lanes = []
    with (directory / 'act.mem').open('w') as acts, (directory / 'weight.mem').open('w') as weights, \
            (directory / 'resident_w.mem').open('w') as resident, (directory / 'tiles.csv').open('w', newline='') as f:
        coords = csv.writer(f)
        coords.writerow(('tile', 'rhs_pass', 'm0', 'k0', 'n0', 'valid_m', 'valid_k', 'valid_n'))
        for k0 in range(0, full_k, K_MAX):
            if min(K_MAX, full_k - k0) != k:
                continue
            ks = slice(k0, k0 + k)
            for n0 in range(0, n, cols):
                ns = slice(n0, n0 + cols)
                rhs = b[ks, ns]
                for which, w in rhs_passes(rhs, bits, paired):
                    encoded = weight_rows(w, c)
                    w32 = w.astype(np.int32)
                    for mi, m0 in enumerate(range(0, m, p)):
                        ms = slice(m0, m0 + p)
                        lhs = a[ms, ks]
                        padded = np.zeros((k, p), dtype=np.int8)
                        padded[:, :len(lhs)] = lhs.T
                        acts.write(hex_rows(padded))
                        weights.write(encoded)
                        if mi % reuse == 0:
                            resident.write(encoded)
                        reconstructed[ms, ns] += logical_partial(lhs, w32, which)
                        coords.writerow((tile, which, m0, k0, n0, len(lhs), k, rhs.shape[1]))
                        valid_lanes.append(len(lhs) * w.shape[1])
                        tile += 1
    tile_issues = []
    issued = make_reference(directory, k, tile, lanes=LANES, tile_issues=tile_issues, p=p, c=c)
    return dict(k=k, tiles=tile, reuse_tiles=reuse, dense_issues=4*k*tile, skip_issues=issued,
                dense_mapped_slots=4*k*sum(valid_lanes),
                skip_mapped_slots=sum(count*lanes for count, lanes in zip(tile_issues, valid_lanes)))


def shared_rhs_fusion(members):
    return len(members) > 1 and all(member.get('head') is not None for member in members)


def output_slices(members):
    if shared_rhs_fusion(members):
        start = 0
        for member in members:
            stop = start + member['m']
            yield dict(operator=f"{member['operator']}.h{member['head']}", axis='m', start=start, stop=stop)
            start = stop
        return
    start = 0
    for member in members:
        stop = start + member['n']
        yield dict(operator=member['operator'], start=start, stop=stop)
        start = stop


def fused_entry(name, members, p=P):
    first = members[0]
    if shared_rhs_fusion(members):
        for member in members:
            if (instances(member) != 1 or member['operator'] != first['operator']
                    or member['k'] != first['k'] or member['n'] != first['n']
                    or member['rhs_bits'] != first['rhs_bits']):
                raise ValueError(f"{name}: incompatible MQA operator shape or precision at {member}")
        for member in members[:-1]:
            if member['m'] % p != 0:
                raise ValueError(f"{name}: head M={member['m']} must align to P={p} to preserve per-head BGs")
        total_m = sum(member['m'] for member in members)
        p8_skip = [sum(member['m'] * member['sample_lhs_skip'][g] for member in members) / total_m
                   for g in range(4)]
        return dict(operator=first['operator'], m=total_m, k=first['k'], n=first['n'],
                    lhs_shape=[1, 1, total_m, first['k']], rhs_bits=first['rhs_bits'],
                    sample_lhs_skip=p8_skip, episode_lhs_skip=first.get('episode_lhs_skip'),
                    fusion='rows')
    for member in members:
        if (instances(member) != 1 or member['rhs_bits'] != 4 or member['lhs_shape'] != first['lhs_shape']
                or member.get('scales', {}).get('a_interval') != first.get('scales', {}).get('a_interval')):
            raise ValueError(f"{name}: incompatible IA shape or scale at {member['operator']}")
    return dict(operator=name, m=first['m'], k=first['k'], n=sum(member['n'] for member in members),
                lhs_shape=first['lhs_shape'], rhs_bits=4, sample_lhs_skip=first['sample_lhs_skip'],
                episode_lhs_skip=first.get('episode_lhs_skip'))


def pack_skip_rates(a, p, bits=8):
    """Zero fraction per physical BG plane after regrouping captured token rows."""
    m, k = a.shape
    rows = np.pad(a, ((0, -m % p), (0, 0))).reshape(-1, p, k)
    negative = rows < 0
    magnitude = np.where(negative, ~rows, rows)
    rates = []
    for plane in range(bits // 2):
        live = ((magnitude >> (2*plane)) & 3) != 0
        if plane == 0:
            live |= negative  # the bipolar encoding adds one to negative low digits
        rates.append(float(np.mean(~np.any(live, axis=1))))
    return rates


def prepare(source, directory, entry, paired=False, members=None, p=P, c=C):
    if paired and entry['operator'] != 'pv':
        raise ValueError('Paired W4 columns apply only to PV')
    members = [entry] if members is None else members
    captures = [load_capture(source, member) for member in members]
    a, b, bias, _ = captures[0]
    row_fused = len(captures) > 1 and (entry.get('fusion') == 'rows' or shared_rhs_fusion(members))
    if row_fused:
        for member in members[:-1]:
            if member['m'] % p != 0:
                raise ValueError(f"{entry['operator']}: head M={member['m']} must align to P={p}")
        for member, (_, other_b, other_bias, _) in zip(members[1:], captures[1:]):
            if not np.array_equal(b, other_b) or not np.array_equal(bias, other_bias):
                raise ValueError(f"{entry['operator']}: shared RHS or bias differs at head {member['head']}")
        a = np.concatenate([capture[0] for capture in captures], axis=0)
    elif len(captures) > 1:
        for member, (other_a, _, _, _) in zip(members[1:], captures[1:]):
            if not np.array_equal(a, other_a):
                raise ValueError(f"{entry['operator']}: quantized IA differs at {member['operator']}")
        b = np.concatenate([capture[1] for capture in captures], axis=1)
        bias = np.concatenate([capture[2] for capture in captures])
    reconstructed = np.broadcast_to(bias, (a.shape[0], b.shape[1])).copy()
    widths = sorted({min(K_MAX, a.shape[1] - k0) for k0 in range(0, a.shape[1], K_MAX)}, reverse=True)
    groups = []
    for k in widths:
        part = directory / f'k{k}'
        part.mkdir(parents=True)
        groups.append(write_group(part, a, b, entry['rhs_bits'], k, reconstructed, paired, p, c))
    dense = sum(g['dense_issues'] for g in groups)
    skip = sum(g['skip_issues'] for g in groups)
    physical_rates = pack_skip_rates(a, p)
    np.testing.assert_allclose(1 - skip / dense, np.mean(physical_rates), atol=1e-12, rtol=0,
                               err_msg=f"{entry['operator']}: reference issues disagree with P{p} packs")
    if row_fused:
        for member, rows, capture in zip(members, output_slices(members), captures):
            actual = reconstructed[rows['start']:rows['stop'], :]
            np.testing.assert_array_equal(actual, capture[3], err_msg=rows['operator'])
            np.testing.assert_allclose(pack_skip_rates(capture[0], 8), member['sample_lhs_skip'], atol=1e-8, rtol=0,
                                       err_msg=f"{rows['operator']}: P8 BG rates disagree with captured metadata")
    else:
        capture_rates = physical_rates if p == 8 else pack_skip_rates(a, 8)
        for member, channels, capture in zip(members, output_slices(members), captures):
            actual = reconstructed[:, channels['start']:channels['stop']]
            np.testing.assert_array_equal(actual, capture[3], err_msg=member['operator'])
            np.testing.assert_allclose(capture_rates, member['sample_lhs_skip'], atol=1e-8, rtol=0,
                                       err_msg=f"{member['operator']}: P8 BG rates disagree with captured metadata")
    return groups
