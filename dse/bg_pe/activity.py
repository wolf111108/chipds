#!/usr/bin/env python3
"""Legal synthetic BG traces for SAIF, shared across matched PE candidates."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import re

from generate import HERE, ROOT


def make_tb(s, period, samples, az, wz, mode):
    wb, r, c = (s[k] for k in ('wb', 'r', 'c'))
    mac = s['boundary'] == 'accumulate'
    if s['boundary'] not in ('products', 'accumulate'):
        raise ValueError('synthetic BG activity uses products/accumulate tops; mixed has a different input domain')
    ow = 32 if mac else wb+3
    groups = max(1, int(mode[1:])//wb)
    weight_adjust = "if (w[j*WB+3]) w[j*WB +: WB] = w[j*WB +: WB] | 8'hf0;" if wb == 8 and mode == 'w4' else ''
    value_mask = 15 if wb == 8 and mode == 'w4' else (1<<wb)-1
    result_port = '.sums(result), .act_shift(act_shift)' if mac else '.products(result)'
    return f'''`timescale 1ns/1ps
module tb_activity;
    localparam R={r}, C={c}, WB={wb};
    reg clk=0;
    always #{period/2:.9g} clk=~clk;
    reg rst=1, ce=1, in_valid=1;
    reg [3*R-1:0] d='0;
    reg [R-1:0] token_sign='0;
    reg [WB*C-1:0] w='0;
    reg [C-1:0] w_signed='0;
    reg [5*R-1:0] act_shift='0;
    wire out_valid;
    wire [R*C*{ow}-1:0] result;
    {s['name']} dut (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d), .token_sign(token_sign), .w(w), .w_signed(w_signed),
        .out_valid(out_valid), {result_port}
    );
    reg [31:0] seed=32'd20261112;
    function [31:0] random32;
        begin seed=seed*32'd1664525+32'd1013904223; random32=seed^(seed>>16); end
    endfunction
    integer n,i,j,value,nnz_a,nnz_w,nonzero_products=0;
    initial begin
        for (n=0; n<{samples+80}; n=n+1) begin
            @(negedge clk);
            rst=(n<32);
            nnz_a=0; nnz_w=0;
            for (i=0; i<R; i=i+1) begin
                value=(random32()%100 < {az}) ? 0 : 1+random32()%4;
                d[i*3 +: 3]=value;
                token_sign[i]=(value==4) ? 1'b1 : random32();
                act_shift[i*5 +: 5]=2*(n%4);
                if (value!=0) nnz_a=nnz_a+1;
            end
            for (j=0; j<C; j=j+1) begin
                w[j*WB +: WB]=(random32()%100 < {wz}) ? 0 : 1+random32()%{value_mask};
                {weight_adjust}
                w_signed[j]=(j%{groups}=={groups-1});
                if (w[j*WB +: WB]!=0) nnz_w=nnz_w+1;
            end
            if (n>=64 && n<64+{samples}) nonzero_products=nonzero_products+nnz_a*nnz_w;
        end
        $display("TRACE nonzero_products=%0d issued_products={samples*r*c}", nonzero_products);
        $finish;
    end
endmodule
'''


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('run_dir', type=Path)
    p.add_argument('case')
    p.add_argument('a_zero', type=int)
    p.add_argument('w_zero', type=int)
    p.add_argument('mode', choices=['w4', 'w8'])
    p.add_argument('--samples', type=int, default=4096)
    p.add_argument('--finish', action='store_true')
    a = p.parse_args()
    if not 0 <= a.a_zero <= 100 or not 0 <= a.w_zero <= 100 or a.samples < 16:
        p.error('zero percentages must be 0..100 and samples >=16')
    manifest = json.loads((a.run_dir/'manifest.json').read_text())
    for name, digest in manifest['source_sha256'].items():
        if hashlib.sha256((ROOT/name).read_bytes()).hexdigest() != digest:
            raise ValueError(f'source changed since routed run: {name}')
    s = next(s for s in manifest['cases'] if s['name'] == a.case)
    with (a.run_dir/'summary.csv').open() as f:
        rows = [r for r in csv.DictReader(f) if r['case']==a.case and r['stage']=='route']
    if len(rows) != 1:
        raise ValueError('exactly one routed result required')
    m = rows[0]
    directory = a.run_dir/a.case/f'activity_a{a.a_zero}_w{a.w_zero}_{a.mode}_n{a.samples}'
    directory.mkdir(parents=True, exist_ok=True)
    if not a.finish:
        (directory/'tb_activity.sv').write_text(make_tb(s, float(m['period_ns']), a.samples, a.a_zero, a.w_zero, a.mode))
        metadata = dict(source_sha256=manifest['source_sha256'], case=a.case, seed=20261112,
                        a_zero_percent=a.a_zero, w_zero_percent=a.w_zero, mode=a.mode,
                        samples=a.samples, period_ns=m['period_ns'], activity_kind='synthetic RTL SAIF',
                        denominator='issued BG products, including zero products',
                        excludes='reset/warmup; weight-BG compaction and weight shift/reduction')
        (directory/'activity.json').write_text(json.dumps(metadata, indent=2)+'\n')
        # Tcl reads fixed, whitespace-safe numeric fields from this file.
        (directory/'run.args').write_text(f"{m['period_ns']} {a.samples} {s.get('core','-')}\n")
        print(directory.resolve())
        return
    model = f'saif_synthetic_a{a.a_zero}_w{a.w_zero}_{a.mode}_n{a.samples}_seed20261112'
    q = power_row(m, directory/'power_saif.rpt', model)
    with (directory/'power_summary.csv').open('w') as f:
        writer=csv.DictWriter(f, fieldnames=list(q))
        writer.writeheader(); writer.writerow(q)
    print(directory/'power_summary.csv')


def power_row(m, report_path, model):
    report = report_path.read_text()
    q = {key: m[key] for key in ('case', 'part', 'period_ns', 'products_per_cycle', 'dsp48e1', 'setup_slack_ns', 'hold_slack_ns')}
    q['activity_model'] = model
    for label, key in (('Total On-Chip Power', 'total_on_chip_w'), ('Dynamic', 'dynamic_w'), ('Device Static', 'device_static_w')):
        found = re.search(r'^\s*\|\s*'+re.escape(label)+r'\s*\(W\)\s*\|\s*(<?)\s*([0-9]+(?:\.[0-9]+)?)\s*\|', report, re.M)
        if not found:
            raise ValueError(f'missing {label} in report')
        q[key] = ''.join(found.groups())
    dynamic = q['dynamic_w']
    energy = float(dynamic.lstrip('<'))*float(m['period_ns'])*1000/int(m['products_per_cycle'])
    q['dynamic_pj_per_product'] = ('<' if dynamic.startswith('<') else '')+f'{energy:.6g}'
    return q


if __name__ == '__main__':
    main()
