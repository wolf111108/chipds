"""Synthetic OpenPI pi05 action-expert block for the 10x256 soft16 replay."""
from pathlib import Path
import sys

import numpy as np

REPO_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO_ROOT / 'v2/sim/soft16'))

from block_runner import PROFILES, report_block, run_operator, write_json
from replay_lib import CLOCK_PERIOD_NS, digest, save_csv
from vectors import LANES, fused_entry, output_slices, pack_skip_rates

ROWS, COLS = 10, 256
WIDTH, MLP, HEADS, HEAD_DIM, HORIZON, LAYERS = 1024, 4096, 8, 256, 50, 18
DEFAULT_PREFIX = 3 * 256 + 200
OPENPI_REV = '215abfb217dbac7d5f1273282331b9b1866c0479'


def bg50(rng, rows, k, bits, *, nonnegative=False):
    """Generate signed bipolar codes with exactly half of the P10/K/digit groups zero."""
    blocks = (rows + ROWS - 1) // ROWS
    shape = (blocks, k, ROWS)
    magnitude = np.zeros(shape, np.uint8)
    for plane in range(bits // 2):
        size = blocks * k
        # If size is odd, alternate the extra zero across planes (exact overall).
        active = np.ones(size, dtype=bool)
        active[rng.choice(size, (size + plane % 2) // 2, replace=False)] = False
        active = active.reshape(blocks, k)
        limit = 2 if plane == bits // 2 - 1 else 4
        digits = rng.integers(0, limit, shape, dtype=np.uint8)
        # A witness in a valid lane keeps a live group live, including the M=1 projections.
        block, index = np.nonzero(active)
        lane = rng.integers(np.minimum(ROWS, rows - block * ROWS))
        digits[block, index, lane] = rng.integers(1, limit, size=len(block), dtype=np.uint8)
        magnitude |= (digits * active[:, :, None]) << (2 * plane)
        if plane == 0:
            low_active = active
    values = magnitude.view(np.int8)
    if not nonnegative:
        # Negative bipolar codes always issue plane zero, including -1.
        negative = rng.integers(0, 2, shape, dtype=np.uint8).astype(bool) & low_active[:, :, None]
        values = np.where(negative, ~values, values)
    return np.ascontiguousarray(values.transpose(0, 2, 1).reshape(-1, k)[:rows])


def block_macs(prefix):
    q_width = HEADS * HEAD_DIM
    projections = HORIZON * (WIDTH * (q_width + 2 * HEAD_DIM) + q_width * WIDTH + 3 * WIDTH * MLP)
    attention = 2 * HEADS * HORIZON * HEAD_DIM * (prefix + HORIZON)
    modulation = 2 * WIDTH * (3 * WIDTH)
    return projections + attention + modulation


def generate(source, prefix, seed):
    """Persist the logical operands and independent INT32 products for one block."""
    source.mkdir(parents=True)
    rng = np.random.default_rng(seed)
    records, jobs = {}, {}

    def rhs(k, n, bits):
        # Group consecutive output columns at fixed reduction index.
        return np.ascontiguousarray(bg50(rng, n, k, bits).T)

    def add(job, op, a, b, bits, head=None):
        m, k = a.shape
        n = b.shape[1]
        left_rates = pack_skip_rates(a, ROWS)
        right_rates = pack_skip_rates(b.T, ROWS, bits)
        if not all(np.isclose(np.mean(r), 0.5, atol=1e-12, rtol=0) for r in (left_rates, right_rates)):
            raise ValueError(f'{op}: generated BGs differ from 50%')
        key = op if head is None else f'{op}.h{head}'
        path = source / f'{key}.npz'
        np.savez(path, a_mk=a, b_kn=b, rhs_bits=bits, bias_i32=np.zeros(n, np.int32),
                 normal_i32=a.astype(np.int32) @ np.asfortranarray(b, dtype=np.int32))
        records[key] = dict(operator=op, head=head, m=m, k=k, n=n, rhs_bits=bits, file=path.name,
                            sha256=digest(path), lhs_shape=[1, m, k] if head is None else [1, 1, m, k],
                            sample_lhs_skip=pack_skip_rates(a, 8), lhs_p10_skip=left_rates,
                            rhs_n10_skip=right_rates)
        jobs.setdefault(job, []).append(key)

    context = prefix + HORIZON
    cond = bg50(rng, 1, WIDTH, 8)
    add('attn_mod', 'attn_mod', cond, rhs(WIDTH, 3 * WIDTH, 4), 4)
    pre_attn = bg50(rng, HORIZON, WIDTH, 8)
    for name, n in [('q_proj', HEADS * HEAD_DIM), ('k_proj', HEAD_DIM), ('v_proj', HEAD_DIM)]:
        add('qkv_proj', name, pre_attn, rhs(WIDTH, n, 4), 4)
    keys_t, values = rhs(HEAD_DIM, context, 8), rhs(context, HEAD_DIM, 8)
    for head in range(HEADS):
        add('qk', 'qk', bg50(rng, HORIZON, HEAD_DIM, 8), keys_t, 8, head)
        add('pv', 'pv', bg50(rng, HORIZON, context, 8, nonnegative=True), values, 8, head)
    add('o_proj', 'o_proj', bg50(rng, HORIZON, HEADS * HEAD_DIM, 8), rhs(HEADS * HEAD_DIM, WIDTH, 4), 4)
    add('ffn_mod', 'ffn_mod', cond, rhs(WIDTH, 3 * WIDTH, 4), 4)
    pre_ffn = bg50(rng, HORIZON, WIDTH, 8)
    for name in ('gate_proj', 'up_proj'):
        add('gate_up_proj', name, pre_ffn, rhs(WIDTH, MLP, 4), 4)
    add('down_proj', 'down_proj', bg50(rng, HORIZON, MLP, 8), rhs(MLP, WIDTH, 4), 4)
    if sum(e['m'] * e['k'] * e['n'] for e in records.values()) != block_macs(prefix):
        raise ValueError('pi05 block MAC accounting mismatch')
    manifest = dict(input_kind='synthetic_pi05_bg50', openpi_revision=OPENPI_REV, seed=seed,
                    prefix_tokens=prefix, suffix_tokens=HORIZON, kv_tokens=context, query_heads=HEADS,
                    kv_heads=1, head_dim=HEAD_DIM, layers=LAYERS, block=0, logical_macs=block_macs(prefix),
                    operators=records, jobs=jobs)
    write_json(source/'manifest.json', manifest)
    return manifest


def run_pi05(out: Path, prefix, seed, rate, sim, prepare_only):
    source = out/'inputs'
    manifest = generate(source, prefix, seed)
    jobs, records = manifest['jobs'], manifest['operators']
    attention_method = 'all_query_heads_rtl_shared_kv'
    work = dict(manifest_sha256=digest(source/'manifest.json'), input_kind=manifest['input_kind'],
                logical_macs=manifest['logical_macs'], prefix_tokens=prefix, attention_method=attention_method,
                array_rows=ROWS, array_cols=COLS, profiles=PROFILES, input_gbps=rate, clock_ns=CLOCK_PERIOD_NS,
                drain_lanes=LANES, sim=sim, pv_layout='paired', linear_layout='fused', prepare_only=prepare_only,
                output_slices={job: list(output_slices([records[key] for key in keys])) for job, keys in jobs.items()})
    write_json(out/'workload.json', work)
    runs, groups, operators = {}, [], []
    for job, keys in jobs.items():
        sources = [records[key] for key in keys]
        entry = fused_entry(job, sources, p=ROWS) if len(sources) > 1 else sources[0]
        layout = {'qk': 'serial', 'pv': 'paired'}.get(entry['operator'], 'w4')
        print(f"pi05 {job}: M,K,N={entry['m']},{entry['k']},{entry['n']}", flush=True)
        parts, rows = run_operator(out, source, out/job, entry, sources, job, layout, PROFILES,
                                   rate, sim, ROWS, COLS, runs, prepare_only)
        if not prepare_only:
            for r in rows:
                r['operator'] = job
            groups.extend(parts)
            operators.extend(rows)
            save_csv(out/'groups.csv', groups)
            save_csv(out/'operators.csv', operators)
    if not prepare_only:
        for profile in PROFILES:
            measured = sum(r['logical_macs'] for r in operators if r['profile'] == profile)
            if measured != manifest['logical_macs']:
                raise ValueError(f'{profile}: replayed {measured} MACs, expected {manifest["logical_macs"]}')
        report_block(out, operators, 0, rate, True, ROWS, COLS, expected_jobs=set(jobs),
                     attention_heads=HEADS, attention_method=attention_method, layers=LAYERS)
