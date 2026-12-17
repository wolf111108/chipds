#!/usr/bin/env python3
"""P3: Matched 10x256 (2,560 products/cycle) W4 DSP packing DSE + 200-MHz RTL SAIF power."""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import random
import subprocess
import sys
from pathlib import Path

EXP_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = EXP_DIR.parents[1]
BG_PE_DIR = REPO_ROOT / 'dse/bg_pe'
sys.path.insert(0, str(BG_PE_DIR))

from activity import power_row
from generate import case as make_case, emit_case, plan as make_plan

PART = 'xc7vx690tffg1761-2'
PERIOD_NS = 5.0
R, C, WB = 10, 256, 4
PRODUCTS = R * C  # 2,560
SAMPLES = 4096
SEED = 20261207
DSP_LUT_WEIGHT = 72


def build_specs() -> list[dict]:
    """Build all 7 matched 10x256 W4 multiplier-array candidates (preferred_partitions(10) + soft + r2c3):
    soft (0), 2x2 (640), 3x2/p3_3_3_1 (384+256 soft), 2x3/r2c3 (425+10 soft),
    4x2/p4_4_2 (384), 6x2/p6_4 (256), 8x2/p8_2 (256).
    """
    specs = [
        make_case(WB, R, C, 'soft',       [dict(row=0, col=0, r=R, c=C, layout='soft')], 'array', gate=0),
        make_case(WB, R, C, 'p2_2_2_2_2', make_plan(WB, R, C, (2, 2, 2, 2, 2), tile_c=2), 'array', gate=0),
        make_case(WB, R, C, 'p3_3_3_1',   make_plan(WB, R, C, (3, 3, 3, 1),    tile_c=2), 'array', gate=0),
        make_case(WB, R, C, 'r2c3',       make_plan(WB, R, C, (2, 2, 2, 2, 2), tile_c=3), 'array', gate=0),
        make_case(WB, R, C, 'p4_4_2',     make_plan(WB, R, C, (4, 4, 2),       tile_c=2), 'array', gate=0),
        make_case(WB, R, C, 'p6_4',       make_plan(WB, R, C, (6, 4),          tile_c=2), 'array', gate=0),
        make_case(WB, R, C, 'p8_2',       make_plan(WB, R, C, (8, 2),          tile_c=2), 'array', gate=0),
    ]
    for s in specs:
        s['boundary'] = 'products'
    assert [s['expected_dsp'] for s in specs] == [0, 640, 384, 425, 384, 256, 256]
    return specs


def generate_rtl(gen_dir: Path, specs: list[dict]) -> None:
    gen_dir.mkdir(parents=True, exist_ok=True)
    tsv_lines = []
    for s in specs:
        emit_case(s, gen_dir)
        tsv_lines.append('\t'.join(map(str, [
            s['name'], s['scope'], s['boundary'], s['wb'], s['r'], s['c'],
            s['products_per_cycle'], s['expected_dsp'], s['soft_products'], s['gate'], '-',
        ])))
    (gen_dir / 'cases.tsv').write_text('\n'.join(tsv_lines) + '\n')

    src_hashes = {}
    for rel in sorted(p.relative_to(REPO_ROOT).as_posix() for p in (REPO_ROOT / 'rtl/bg_pe').glob('*.sv')):
        src_hashes[rel] = hashlib.sha256((REPO_ROOT / rel).read_bytes()).hexdigest()
    src_hashes['dse/bg_pe/generate.py'] = hashlib.sha256((BG_PE_DIR / 'generate.py').read_bytes()).hexdigest()
    manifest = dict(
        experiment='P3_10x256_w4_packing_dse',
        part=PART,
        period_ns=PERIOD_NS,
        source_sha256=src_hashes,
        cases=specs,
    )
    (gen_dir / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'[generate] Emitted 3 10x256 W4 tops in {gen_dir}: {[s["name"] for s in specs]}')


def generate_shared_trace(saif_dir: Path) -> tuple[Path, dict]:
    """Generate one shared 50%-zero 10-token W4 stimulus (4096 measured + 64 warmup cycles)."""
    saif_dir.mkdir(parents=True, exist_ok=True)
    path = saif_dir / 'inputs.mem'
    meta_path = saif_dir / 'trace.json'
    if path.is_file() and meta_path.is_file():
        meta = json.loads(meta_path.read_text())
        if meta.get('seed') == SEED and meta.get('samples') == SAMPLES and meta.get('r') == R:
            return path, meta

    rng = random.Random(SEED)
    all_codes = [[(int(q < 0), (((~q if q < 0 else q) >> (2 * g)) & 3) + int(g == 0 and q < 0))
                  for q in range(-128, 128)] for g in range(4)]
    zero_codes = [[lane for lane in level if lane[1] == 0] for level in all_codes]
    mask = [True, False] * (SAMPLES // 2)
    rng.shuffle(mask)

    zero_lanes = zero_weights = 0
    # Packing per line (hex): w[1023:0] (256 hex) | token_sign[9:0] (3 hex = 12 bits) | d[29:0] (8 hex = 32 bits)
    # Total = 267 hex chars = 1068 bits; tb slices [1067:44]=w, [41:32]=token_sign, [29:0]=d.
    with path.open('w') as f:
        for n in range(64 + SAMPLES):
            zero = mask[n - 64] if n >= 64 else bool(rng.getrandbits(1))
            level = n % 4
            while True:
                pool = zero_codes[level] if zero else all_codes[level]
                lanes = [rng.choice(pool) for _ in range(R)]
                digits = [d for _, d in lanes]
                if zero or any(digits):
                    break
            signs = sum(sign << i for i, (sign, _) in enumerate(lanes))
            weights = rng.getrandbits(C * WB)  # 256 signed INT4 codes
            w_hex = f'{weights:0256x}'
            packed_d = sum(d << (3 * i) for i, d in enumerate(digits))
            f.write(f'{w_hex}{signs:03x}{packed_d:08x}\n')
            if n >= 64:
                zero_lanes += digits.count(0)
                zero_weights += w_hex.count('0')

    meta = dict(
        model='synthetic_w4_p10_pack50',
        r=R, c=C, wb=WB, seed=SEED, samples=SAMPLES, warmup_cycles=64,
        zero_packs=sum(mask), zero_activation_lanes=zero_lanes, zero_weight_lanes=zero_weights,
        sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
    )
    meta_path.write_text(json.dumps(meta, indent=2) + '\n')
    print(f'[trace] Generated shared 10-token 50%-zero W4 trace: {path} (sha256={meta["sha256"][:12]})')
    return path, meta


def make_tb(name: str, mem_path: Path) -> str:
    literal = str(mem_path).replace('\\', '\\\\').replace('"', '\\"')
    pw = R * C * (WB + 3)  # 10 * 256 * 7 = 17,920 bits
    return f'''`timescale 1ns/1ps
module tb_activity;
    reg clk = 0, rst = 1;
    always #2.5 clk = ~clk;
    reg [{3*R-1}:0] d;
    reg [{R-1}:0] token_sign;
    reg [{C*WB-1}:0] w;
    reg [1067:0] stimulus [0:{SAMPLES+63}];
    wire out_valid;
    wire [{pw-1}:0] products;
    {name} dut(
        .clk(clk), .rst(rst), .ce(1'b1), .in_valid(1'b1),
        .d(d), .token_sign(token_sign), .w(w), .w_signed({{{C}{{1'b1}}}}),
        .out_valid(out_valid), .products(products)
    );
    integer n;
    initial begin
        $readmemh("{literal}", stimulus);
        for (n = 0; n < {SAMPLES+64}; n = n + 1) begin
            if (n > 0) @(negedge clk);
            rst = (n < 32);
            w = stimulus[n][1067:44];
            token_sign = stimulus[n][41:32];
            d = stimulus[n][29:0];
            if (^stimulus[n] === 1'bx) $fatal(1, "Missing stimulus at cycle %0d", n);
        end
        repeat (4) @(posedge clk);
        $finish;
    end
endmodule
'''


def run_cmd(cmd: list[str], cwd: Path, log_path: Path) -> None:
    print(f'[cmd] {" ".join(cmd)} (log: {log_path})')
    with log_path.open('w') as lf:
        rc = subprocess.run(cmd, cwd=cwd, stdout=lf, stderr=subprocess.STDOUT).returncode
    if rc != 0:
        raise RuntimeError(f'Command failed (rc={rc}), inspect {log_path}')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=REPO_ROOT / 'outputs/2026-12-07_dse_10x256-packing-saif')
    parser.add_argument('--evidence', type=Path, default=EXP_DIR / 'evidence')
    parser.add_argument('--prepare-only', action='store_true', help='Generate RTL, manifest, and shared SAIF stimulus only.')
    parser.add_argument('--aggregate-only', action='store_true', help='Skip Vivado route/SAIF and aggregate existing reports.')
    args = parser.parse_args()

    out = args.out.resolve()
    gen_dir = out / 'generated'
    route_dir = out / 'routed'
    saif_dir = out / 'saif_w4_p10'

    specs = build_specs()
    generate_rtl(gen_dir, specs)
    mem_path, trace_meta = generate_shared_trace(saif_dir)

    for s in specs:
        cdir = saif_dir / s['name']
        cdir.mkdir(parents=True, exist_ok=True)
        emit_case(s, cdir)
        (cdir / 'run.args').write_text(f'{PERIOD_NS} {SAMPLES} -\n')
        (cdir / 'tb_activity.sv').write_text(make_tb(s['name'], mem_path))

    if args.prepare_only:
        print(f'Prepared P3 RTL + SAIF testbenches in {out}.')
        return

    if not args.aggregate_only:
        # 1. Vivado OOC synth -> opt -> place -> phys_opt -> route (reuses exact dse/bg_pe/run_dse.tcl)
        run_cmd([
            'vivado', '-mode', 'batch', '-nojournal', '-nolog',
            '-source', str(BG_PE_DIR / 'run_dse.tcl'),
            '-tclargs', str(gen_dir), 'all', str(PERIOD_NS), 'route', PART, str(route_dir),
        ], REPO_ROOT, out / 'vivado_route.log')

        # 2. Vivado xsim RTL SAIF + read_saif + report_power on each routed DCP
        for s in specs:
            name = s['name']
            if (saif_dir / name / 'power_saif.rpt').is_file():
                print(f'[skip] {name} already has power_saif.rpt')
                continue
            run_cmd([
                'vivado', '-mode', 'batch', '-nojournal', '-nolog',
                '-source', str(BG_PE_DIR / 'run_activity.tcl'),
                '-tclargs', 'prepared_w4', str(route_dir), name, str(saif_dir),
            ], REPO_ROOT, saif_dir / f'vivado_saif_{name}.log')

    # 3. Aggregate routed resource + timing + SAIF power into evidence/comparison.csv
    route_rows = {}
    with (route_dir / 'summary.csv').open() as f:
        for r in csv.DictReader(f):
            if r['stage'] == 'route':
                route_rows[r['case']] = r

    results = []
    for s in specs:
        name = s['name']
        rr = route_rows[name]
        pr = power_row(rr, saif_dir / name / 'power_saif.rpt', f'saif_w4_p10_pack50_{trace_meta["sha256"][:8]}')
        lut = int(rr['lut_cells'])
        ff = int(rr['ff_cells'])
        dsp = int(rr['dsp48e1'])
        eq_lut = lut + DSP_LUT_WEIGHT * dsp
        dyn_w = float(pr['dynamic_w'])
        results.append(dict(
            case=name,
            strategy=s['strategy'],
            products_per_cycle=PRODUCTS,
            dsp48e1=dsp,
            lut_cells=lut,
            ff_cells=ff,
            slice_sites=rr['slice_sites'],
            eq_lut=eq_lut,
            setup_slack_ns=float(rr['setup_slack_ns']),
            hold_slack_ns=float(rr['hold_slack_ns']),
            reg_setup_ns=float(rr['reg_setup_ns']),
            reg_hold_ns=float(rr['reg_hold_ns']),
            timing_met=(float(rr['reg_setup_ns']) >= 0.0 and float(rr['reg_hold_ns']) >= 0.0),
            dynamic_w=dyn_w,
            dynamic_pj_per_product=dyn_w * PERIOD_NS * 1e3 / PRODUCTS,
            total_on_chip_w=float(pr['total_on_chip_w']),
        ))

    soft_w = next(r['dynamic_w'] for r in results if r['strategy'] == 'soft')
    p22_w = next(r['dynamic_w'] for r in results if r['strategy'] == 'p2_2_2_2_2')
    for r in results:
        r['saving_vs_soft_pct'] = 100.0 * (soft_w - r['dynamic_w']) / soft_w
        r['saving_vs_2x2_pct'] = 100.0 * (p22_w - r['dynamic_w']) / p22_w

    args.evidence.mkdir(parents=True, exist_ok=True)
    with (args.evidence / 'comparison.csv').open('w', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(results[0].keys()))
        w.writeheader()
        w.writerows(results)
    (args.evidence / 'summary.json').write_text(json.dumps(dict(
        experiment='P3_10x256_w4_packing_dse',
        part=PART, period_ns=PERIOD_NS, products_per_cycle=PRODUCTS,
        trace=trace_meta, results=results,
    ), indent=2) + '\n')
    print(f'DONE: wrote {args.evidence / "comparison.csv"}')
    for r in results:
        print(f"  {r['case']:22s}: DSP={r['dsp48e1']:3d} LUT={r['lut_cells']:6d} Eq.LUT={r['eq_lut']:6d} "
              f"dyn={r['dynamic_w']:.3f} W (vs soft {r['saving_vs_soft_pct']:+.1f}%, vs 2x2 {r['saving_vs_2x2_pct']:+.1f}%)")


if __name__ == '__main__':
    main()
