#!/usr/bin/env python3
"""Independent scalar RTL scoreboard, arithmetic enumeration and reset/stall tests."""
import argparse
import concurrent.futures
import itertools
import json
import os
from pathlib import Path
import random
import shlex
import subprocess
import time

from generate import HERE, ROOT, case, emit_case, layouts, legacy_sources


def unpack_model(l, ds, ws):
    aa = sum(x << p for x, p in zip(ds, l['act_offsets']))
    ww = sum(x << p for x, p in zip(ws, l['w_offsets']))
    a, b = (aa, ww) if l['act_on_a'] else (ww, aa)
    residual = 0
    for (start, i, j), bits in zip(l['starts'], l['residual_bits']):
        residual += ((ds[i]*ws[j]) & ((1 << bits)-1)) << start
    signed_b = b-(1 << 18) if b & (1 << 17) else b
    q = a*signed_b + (a << 18 if b & (1 << 17) else 0)-residual
    result = {}
    for (start, i, j), bits in zip(l['starts'], l['residual_bits']):
        hi = (q >> (start+bits)) & ((1 << (l['wb']+2-bits))-1)
        result[i, j] = (hi << bits) | ((ds[i]*ws[j]) & ((1 << bits)-1))
    assert all(result[i, j] == ds[i]*ws[j] for i in range(l['r']) for j in range(l['c']))


def check_math():
    rng = random.Random(20261112)
    counts = {}
    for lid, l in layouts().items():
        count = 0
        # Exhaust every magnitude tuple on tractable boundary cases, including
        # 160,000 W4 4A2W and 25,600 W2 2A5W tuples.
        domain = 5**l['r'] * (1 << l['wb'])**l['c']
        if domain <= 200000:
            for ds in itertools.product(range(5), repeat=l['r']):
                for ws in itertools.product(range(1 << l['wb']), repeat=l['c']):
                    unpack_model(l, ds, ws)
                    count += 1
        else:
            for _ in range(10000):
                unpack_model(l, [rng.randrange(5) for _ in range(l['r'])],
                             [rng.randrange(1 << l['wb']) for _ in range(l['c'])])
                count += 1
        counts[lid] = dict(tuples=count, exhaustive=domain <= 200000)
    # Signed BG decomposition, independent of packing.
    for wb in (2, 4):
        for bits in (4, 8):
            for raw in range(1 << bits):
                values = [(raw >> offset) & ((1 << wb)-1) for offset in range(0, bits, wb)]
                if values[-1] & (1 << (wb-1)):
                    values[-1] -= 1 << wb
                assert sum(v << (i*wb) for i, v in enumerate(values)) == raw-(1 << bits if raw & (1 << (bits-1)) else 0)
    return counts


def bench(s, cycles, dump=None):
    wb, r, c, top = (s[k] for k in ('wb', 'r', 'c', 'name'))
    boundary = s.get('boundary', 'products')
    is_mac, is_mix = boundary in ('accumulate', 'full'), boundary in ('mixed', 'full')
    pw = wb+3
    ow = 32 if is_mac else pw
    input_decl = ''
    portlist = '.clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid), .token_sign(token_sign), '
    if is_mix:
        nweights = c//max(1, 4//wb)
        input_decl += f'reg [{2*r-1}:0] bg; reg [{r-1}:0] is_lsb; reg weight_int4; reg [{8*nweights-1}:0] weights; wire out_weight_int4;'
        portlist += '.bg(bg), .is_lsb(is_lsb), .weight_int4(weight_int4), .weights(weights), '
        if not is_mac:
            portlist += '.out_weight_int4(out_weight_int4), '
        weight_drive = f'for (j=0; j<{nweights}; j=j+1) weights[j*8 +: 8] = (n<512) ? ((n+j*37)&255) : random32();'
        operand_decode = f'''magnitude = bg[i*2 +: 2]+(token_sign[i] && is_lsb[i]);
                groups = weight_int4 ? {max(1, 4//wb)} : {8//wb};
                weight_value = (weights[(j/groups)*8 +: 8] >> ((j%groups)*{wb})) & {(1<<wb)-1};
                if (j%groups == groups-1 && weight_value >= {1<<(wb-1)}) weight_value=weight_value-{1<<wb};'''
        if wb == 8:
            operand_decode = '''magnitude = bg[i*2 +: 2]+(token_sign[i] && is_lsb[i]);
                weight_value = weights[j*8 +: 8];
                if (weight_int4) begin
                    weight_value = weight_value & 15;
                    if (weight_value >= 8) weight_value = weight_value-16;
                end else if (weight_value >= 128) weight_value = weight_value-256;'''
        extra_drive = 'weight_int4=n[0]; for (i=0; i<R; i=i+1) begin bg[i*2 +: 2]=random32(); is_lsb[i]=random32(); end'
    else:
        input_decl += f'reg [{3*r-1}:0] d; reg [{wb*c-1}:0] w; reg [{c-1}:0] w_signed;'
        portlist += '.d(d), .w(w), .w_signed(w_signed), '
        weight_drive = f'''for (j=0; j<C; j=j+1) begin
                w[j*{wb} +: {wb}] = (n<512) ? ((n/5+j)&{(1<<wb)-1}) : random32();
                w_signed[j] = (n<512) ? ((n/({5*(1<<wb)}))&1) : random32();
                if (n%19==0) w[j*{wb} +: {wb}]=0;
            end'''
        if wb == 8:
            weight_drive += " w_signed='1;"
        operand_decode = f'''magnitude=d[i*3 +: 3]; weight_value=w[j*{wb} +: {wb}];
                if (w_signed[j] && weight_value >= {1<<(wb-1)}) weight_value=weight_value-{1<<wb};'''
        extra_drive = 'for (i=0; i<R; i=i+1) begin d[i*3 +: 3]=(n<512) ? (n+i)%5 : random32()%5; if (n%17==0) d[i*3 +: 3]=0; end'
    if is_mac:
        input_decl += f'reg [{r*5-1}:0] act_shift;'
        portlist += '.act_shift(act_shift), .sums(result), '
        extra_drive += ' for (i=0; i<R; i=i+1) act_shift[i*5 +: 5]=(random32()%6)*2;'
    else:
        portlist += '.products(result), '
    portlist += '.out_valid(out_valid)'
    advance = '''expected_valid = ce && valid_pipe[3];
            if (ce && valid_pipe[3]) begin
                for (i=0; i<R*C; i=i+1) expected[i*32 +: 32]=expected[i*32 +: 32]+pipe[3][i*32 +: 32];
            end''' if is_mac else ''
    compare_extra = 'if (out_weight_int4 !== mode_pipe[3]) $fatal(1, "precision tag mismatch");' if is_mix and not is_mac else ''
    reset_extra = 'mode_pipe=0;' if is_mix and not is_mac else ''
    mode_shift = 'mode_pipe={mode_pipe[2:0], weight_int4};' if is_mix and not is_mac else ''
    mode_decl = 'reg [3:0] mode_pipe;' if is_mix and not is_mac else ''
    contribution = 'scalar = scalar <<< act_shift[i*5 +: 5];' if is_mac else ''
    return f'''`timescale 1ns/1ps
module tb;
    localparam R={r}, C={c}, OW={ow};
    reg clk=0; always #2.5 clk=~clk;
    reg rst=1, ce=0, in_valid=0;
    reg [R-1:0] token_sign;
    {input_decl}
    wire out_valid; wire [R*C*OW-1:0] result;
    {top} dut ({portlist});
    reg [R*C*OW-1:0] pipe[0:3], expected;
    reg [3:0] valid_pipe;
    reg expected_valid;
    {mode_decl}
    reg [31:0] seed=32'h6ab01937;
    function [31:0] random32;
        begin seed=seed*32'd1664525+32'd1013904223; random32=seed^(seed >> 16); end
    endfunction
    integer n,i,j,k,magnitude,weight_value,scalar,groups,accepted=0,checked=0;
    initial begin
        {('$dumpfile("'+str(dump)+'"); $dumpvars(0, dut);') if dump else ''}
        for (n=0; n<{cycles+50}; n=n+1) begin
            @(negedge clk);
            rst=(n<44 || n==117 || n==299);
            ce=(n<512) ? (n%11!=0) : (random32()%7!=0);
            if (n==117) ce=0;
            in_valid=(n%9!=0);
            if (n>{cycles+40}) in_valid=0;
            for (i=0; i<R; i=i+1) token_sign[i]=random32();
            {extra_drive}
            {weight_drive}
            @(posedge clk);
            if (rst) begin
                expected='0; valid_pipe=0; expected_valid=0; {reset_extra}
                for (k=0; k<4; k=k+1) pipe[k]='0;
            end else begin
                {advance}
                if (ce) begin
                    for (k=3; k>0; k=k-1) pipe[k]=pipe[k-1];
                    valid_pipe={{valid_pipe[2:0],in_valid}};
                    {mode_shift}
                    for (i=0; i<R; i=i+1) begin
                        for (j=0; j<C; j=j+1) begin
                            {operand_decode}
                            scalar=magnitude*weight_value;
                            if (token_sign[i]) scalar=-scalar;
                            {contribution}
                            pipe[0][(i*C+j)*OW +: OW]=scalar;
                        end
                    end
                    if (in_valid) accepted=accepted+1;
                end
                {'' if is_mac else 'expected=pipe[3]; expected_valid=valid_pipe[3];'}
            end
            #0.1;
            if (result !== expected || out_valid !== expected_valid) begin
                for (i=0; i<R*C; i=i+1) begin
                    if (result[i*OW +: OW] !== expected[i*OW +: OW]) begin
                        $display("Mismatch lane=%0d got=%0d expected=%0d",i,$signed(result[i*OW +: OW]),$signed(expected[i*OW +: OW]));
                        i=R*C;
                    end
                end
                $fatal(1,"{top}: cycle=%0d valid got/expected=%b/%b",n,out_valid,expected_valid);
            end
            {compare_extra}
            checked=checked+1;
        end
        $display("PASS {top} cycles=%0d accepted=%0d lanes=%0d",checked,accepted,R*C);
        $finish;
    end
endmodule
'''


def simulate(s, generated, output, model, cycles, dump=False):
    directory = output/s['name']
    directory.mkdir(parents=True, exist_ok=True)
    tb = directory/'tb.sv'
    tb.write_text(bench(s, cycles, directory/'activity.vcd' if dump else None))
    exe = directory/'sim.vvp'
    command = [os.environ.get('IVERILOG', 'iverilog'), *shlex.split(os.environ.get('IVERILOG_FLAGS', '')), '-g2012', '-s', 'tb', '-o', str(exe)]
    if model == 'behavioral':
        command += ['-DBG_PE_BEHAVIORAL', '-DDSE_BEHAVIORAL']
    else:
        vendor = Path(os.environ['UNISIM_DIR'])
        command += ['-s', 'glbl', str(vendor/'glbl.v'), str(vendor/'DSP48E1.v')]
    command += [str(x) for x in sorted((ROOT/'rtl/bg_pe').glob('*.sv'))]
    if s['wb'] == 8:
        command += [str(x) for x in legacy_sources()]
    command += [str(generated/(s['name']+'.sv'))]
    if 'core' in s:
        command += [str(generated/(s['core']+'.sv'))]
    command += [str(tb)]
    compile_run = subprocess.run(command, capture_output=True, text=True)
    (directory/'compile.log').write_text(compile_run.stdout+compile_run.stderr)
    if compile_run.returncode:
        raise RuntimeError(f"compile failed: {s['name']}\n{compile_run.stderr[-3000:]}")
    run = subprocess.run([os.environ.get('VVP', 'vvp'), str(exe)], capture_output=True, text=True)
    (directory/'simulation.log').write_text(run.stdout+run.stderr)
    if run.returncode or 'PASS ' not in run.stdout:
        raise RuntimeError(f"simulation failed: {s['name']}\n{run.stdout[-3000:]}\n{run.stderr}")
    return dict(name=s['name'], model=model, cycles=cycles+50,
                products_per_cycle=s['r']*s['c'], status='PASS', log=run.stdout.splitlines()[0])


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--generated', type=Path, default=HERE/'out/generated')
    p.add_argument('--model', choices=['behavioral', 'unisim'], default='behavioral')
    p.add_argument('--select', default='all', help='all, ci, tiles, arrays, w8, compare, or exact top name')
    p.add_argument('--jobs', type=int, default=2)
    p.add_argument('--cycles', type=int, default=None)
    p.add_argument('--skip-math', action='store_true')
    p.add_argument('--vcd', action='store_true')
    args = p.parse_args()
    math = {} if args.skip_math else check_math()
    manifest = json.loads((args.generated/'manifest.json').read_text())
    specs = []
    if args.select in ('all', 'ci', 'tiles'):
        for lid, l in layouts().items():
            for gate in (0, 1):
                s = case(l['wb'], l['r'], l['c'], lid,
                         [dict(row=0, col=0, r=l['r'], c=l['c'], layout=lid)], 'tile', gate)
                emit_case(s, args.generated)
                specs.append(s)
    if args.select in ('all', 'arrays'):
        specs += manifest['cases']
    elif args.select == 'w8':
        specs += [s for s in manifest['cases'] if s['wb'] == 8 and
                  (s['scope'] == 'micro' or s['r'] == 8 and s['c'] == 256)]
    elif args.select == 'compare':
        specs += [s for s in manifest['cases'] if s['r'] == 8 and s['c'] == 256 and not s['gate']]
    elif args.select == 'ci':
        specs += [s for s in manifest['cases'] if s['scope']=='micro' or
                  (s['r']==8 and s['c']==256 and (s['boundary']=='products' or s['strategy']=='p4_4' and not s['gate']))]
    elif args.select != 'tiles':
        specs += [s for s in manifest['cases'] if s['name'] == args.select]
    if not specs:
        p.error('no matching cases')
    output = HERE/'out'/f'verify_{args.model}'
    started = time.time()
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futures = [pool.submit(simulate, s, args.generated, output, args.model,
                               args.cycles or (1600 if s['r']*s['c'] < 100 else 128), args.vcd)
                   for s in specs]
        for future in concurrent.futures.as_completed(futures):
            result = future.result()
            results.append(result)
            print(result['log'], flush=True)
    receipt = dict(model=args.model, source_sha256=manifest['source_sha256'], math=math,
                   elapsed_seconds=round(time.time()-started, 2), results=results)
    output.mkdir(exist_ok=True, parents=True)
    (output/'verification.json').write_text(json.dumps(receipt, indent=2)+'\n')
    print(f"PASS {len(results)} RTL configurations; receipt {output/'verification.json'}")


if __name__ == '__main__':
    main()
