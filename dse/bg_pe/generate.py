#!/usr/bin/env python3
"""Generate explicit, auditable PE arrays; no resource extrapolation."""
import argparse
import hashlib
import itertools
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def layout(wb, r, c, act_on_a, act, weight, variant=""):
    slot = wb + 2
    starts = sorted((a+b, i, j) for i, a in enumerate(act) for j, b in enumerate(weight))
    if len({x[0] for x in starts}) != r*c:
        raise ValueError("colliding product starts")
    for offsets, width, limit in ((act, 3, 24 if act_on_a else 18),
                                   (weight, wb, 18 if act_on_a else 24)):
        assert len(offsets) > 0 and offsets[0] == 0
        assert all(y-x >= width for x, y in zip(offsets, offsets[1:]))
        assert offsets[-1]+width <= limit
    residual = [0] + [max(0, slot-(y[0]-x[0])) for x, y in zip(starts, starts[1:])]
    return dict(id=f"w{wb}_r{r}c{c}{variant}", wb=wb, r=r, c=c,
                act_on_a=act_on_a, act_offsets=act, w_offsets=weight,
                starts=[list(x) for x in starts], residual_bits=residual,
                residual_total=sum(residual), residual_max=max(residual),
                unsigned_b_fix=(act[-1]+3 == 18 if not act_on_a else weight[-1]+wb == 18))


def layouts():
    result = []
    for wb in (2, 4):
        s = wb+2
        result += [layout(wb, 2, 2, 0, [0, 2*s], [0, s]),
                   layout(wb, 3, 2, 0, [0, s, 2*s], [0, 3*s]),
                   layout(wb, 2, 3, 1, [0, 3*s], [0, s, 2*s])]
    result += [layout(4, 4, 2, 0, [0, 5, 10, 15], [0, 20]),
               layout(4, 6, 2, 0, [0, 3, 6, 9, 12, 15], [0, 20]),
               layout(4, 8, 2, 1, [0, 3, 6, 9, 12, 15, 18, 21], [0, 14]),
               layout(2, 4, 2, 0, [0, 4, 8, 12], [0, 16]),
               layout(2, 2, 4, 1, [0, 16], [0, 4, 8, 12]),
               layout(2, 2, 5, 1, [0, 20], [0, 4, 8, 12, 16]),
               layout(2, 6, 2, 0, [0, 3, 6, 9, 12, 15], [0, 19]),
               layout(2, 6, 2, 1, [0, 4, 8, 12, 17, 21], [0, 16], "b"),
               layout(2, 8, 2, 1, [0, 3, 6, 9, 12, 15, 18, 21], [0, 16])]
    return {x["id"]: x for x in result}


def partitions(n, maximum=8):
    if n == 0:
        yield ()
    for k in (8, 6, 4, 3, 2, 1):
        if k <= min(n, maximum):
            for rest in partitions(n-k, k):
                yield (k,)+rest


def preferred_partitions(n):
    result = set()
    for k in (2, 3, 4, 6, 8):
        if k <= n:
            q, rem = divmod(n, k)
            # Remainder is filled explicitly; no masked duplicate lanes.
            tail = next(partitions(rem, k))
            result.add((k,)*q+tail)
    return sorted(result)


def plan(wb, r, c, row_parts, tile_c=2, variant=""):
    known = layouts()
    tiles = []
    y = 0
    for height in row_parts:
        for x in range(0, c, tile_c):
            width = min(tile_c, c-x)
            lid = f"w{wb}_r{height}c{width}{variant if height == 6 else ''}"
            # A tail without an exact supported rectangle is computed in fabric.
            tiles.append(dict(row=y, col=x, r=height, c=width,
                              layout=lid if lid in known else "soft"))
        y += height
    assert y == r
    return tiles


def case(wb, r, c, strategy, tiles, scope, gate=0):
    covered = [(t['row']+i, t['col']+j) for t in tiles
               for i in range(t['r']) for j in range(t['c'])]
    assert len(covered) == r*c and len(set(covered)) == r*c
    return dict(name=f"bg{wb}_a{r}c{c}_{strategy}"+("_g" if gate else ""),
                wb=wb, r=r, c=c, scope=scope, strategy=strategy,
                gate=gate, products_per_cycle=r*c,
                expected_dsp=sum(t['layout'] != 'soft' for t in tiles),
                soft_products=sum(t['r']*t['c'] for t in tiles if t['layout'] == 'soft'),
                tiles=tiles)


def catalog(all_compositions=False):
    cases = []
    for wb in (2, 4):
        for scope, dims in (("micro", [(r, 2) for r in (2, 3, 4, 6, 8)]),
                            ("array", [(r, 2048//r) for r in (2, 4, 8, 16)])):
            for r, c in dims:
                cases.append(case(wb, r, c, 'soft', [dict(row=0, col=0, r=r, c=c, layout='soft')], scope))
                candidates = list(partitions(r)) if all_compositions or scope == 'micro' else preferred_partitions(r)
                for parts in candidates:
                    if all(v == 1 for v in parts):
                        continue
                    strategy = 'p'+'_'.join(map(str, parts))
                    cases.append(case(wb, r, c, strategy, plan(wb, r, c, parts), scope))
                if wb == 2 and r >= 6:
                    parts = (6,)*(r//6)+next(partitions(r%6, 6))
                    cases.append(case(wb, r, c, 'r6b', plan(wb, r, c, parts, variant='b'), scope))
                if scope == 'array':
                    for tc in ((3,) if wb == 4 else (3, 4, 5)):
                        cases.append(case(wb, r, c, f'r2c{tc}', plan(wb, r, c, (2,)*(r//2), tc), scope))
        # Gated control for matched soft and packing comparisons; other cases
        # can be generated using --gate-all, without changing the data schedule.
    return cases + w8_catalog(all_compositions)


# Reuse the signed INT8 kernels from the original measured W8 experiment.
W8_MODULES = {2: 'pack_2x2', 3: 'overpack_a_dsp_add',
              4: 'overpack_4x2_dsp_add', 6: 'overpack_6x2_dsp_add',
              8: 'overpack_8x2_dsp_add'}
W8_VARIANTS = {
    'sub': {3: 'overpack_a_dsp_sub'},
    'b_add': {3: 'overpack_b_dsp_add'},
    'fabric': {3: 'overpack_a_fabric', 4: 'overpack_4x2_fabric',
               6: 'overpack_6x2_fabric', 8: 'overpack_8x2_fabric'},
    'b_fabric': {3: 'overpack_b_fabric'},
}


def legacy_sources():
    directory = ROOT/'dse/dsp_packing'
    return [p for p in sorted(directory.glob('*.sv')) if not p.name.startswith('tb_')] + sorted((directory/'dsp').glob('*.sv'))


def w8_catalog(all_compositions=False):
    result = []
    for scope, dims in (('micro', [(r, 2) for r in (2, 3, 4, 6, 8)]),
                        ('array', [(r, 2048//r) for r in (2, 4, 8, 16)])):
        for r, c in dims:
            # Soft blocks share inputs within each strip; synthesis can merge
            # equal input registers across strips just as for packed blocks.
            soft_parts = (8,)*(r//8) + ((r%8,) if r%8 else ())
            candidates = [('soft', soft_parts, {})]
            parts_list = list(partitions(r)) if all_compositions else preferred_partitions(r)
            for parts in parts_list:
                if 1 in parts:
                    continue
                strategy = 'p'+'_'.join(map(str, parts))
                candidates.append((strategy, parts, W8_MODULES))
                for suffix, overrides in W8_VARIANTS.items():
                    if any(height in overrides for height in parts):
                        candidates.append((strategy+'_'+suffix, parts, W8_MODULES | overrides))
            for strategy, parts, modules in candidates:
                tiles = []
                y = 0
                for height in parts:
                    for x in range(0, c, 2):
                        module = modules.get(height, f'soft_{height}x2')
                        tiles.append(dict(row=y, col=x, r=height, c=2,
                                          layout='soft' if strategy=='soft' else 'legacy', module=module))
                    y += height
                result.append(case(8, r, c, strategy, tiles, scope))
    return result


def ports(wb, r, c):
    return f'''    input wire clk, // Core clock.
    input wire rst, // Synchronous abort/clear, overrides ce.
    input wire ce, // Stall the complete pipeline when low.
    input wire in_valid, // One outer-product input vector.
    input wire [{3*r-1}:0] d, // Compensated 0..4 activation magnitudes.
    input wire [{r-1}:0] token_sign, // LSB-first row signs.
    input wire [{wb*c-1}:0] w, // LSB-first raw weight BGs.
    input wire [{c-1}:0] w_signed, // Highest signed BG flag per column.
    output wire out_valid, // Valid aligned to row-major products.
    output wire [{r*c*(wb+3)-1}:0] products // Signed {wb+3}-bit row-major fields.'''


def header(name):
    return f'''// =====================================================================
// Generated by dse/bg_pe/generate.py; do not edit the generated copy.
// File: {name}.sv; Author: Codex; contact: github.com/wolf111108/chipds/issues
// Date: 2026-11-12; revision/configuration: manifest.json; no parameters.
// Numerical/pipeline contract: docs/experiments/BG_PE_DSE.md.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
'''


def packed_offsets(values):
    return sum(x << (8*i) for i, x in enumerate(values))


def emit_case(spec, directory):
    wb, r, c, name = (spec[k] for k in ('wb', 'r', 'c', 'name'))
    pw = wb+3
    known = layouts()
    lines = [header(name), f'module {name} (\n{ports(wb, r, c)}\n);']
    for index, t in enumerate(spec['tiles']):
        tr, tc, y, x = (t[k] for k in ('r', 'c', 'row', 'col'))
        lid = t['layout']
        params = f'.WB({wb}), .R({tr}), .C({tc}), .SOFT({int(lid == "soft")}), .GATE_ZERO({spec["gate"]})'
        if wb != 8 and lid != 'soft':
            l = known[lid]
            params += f', .ACT_ON_A({l["act_on_a"]}), .ACT_OFFSETS(64\'h{packed_offsets(l["act_offsets"]):016x}), .W_OFFSETS(64\'h{packed_offsets(l["w_offsets"]):016x})'
        instance = f'bg_pe_tile #({params}) u_bg_pe_tile_{index}'
        weight_ports = f'.w(w[{wb*x} +: {wb*tc}]), .w_signed(w_signed[{x} +: {tc}]),'
        if wb == 8:
            instance = f"{t['module']} u_w8_{index}"
            weight_ports = f'.w(w[{8*x} +: {8*tc}]),'
        lines += [f'    wire [{tr*tc*pw-1}:0] result_{index};', f'    wire valid_{index};',
                  f'    {instance} (',
                  '        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),',
                  f'        .d(d[{3*y} +: {3*tr}]), .token_sign(token_sign[{y} +: {tr}]),',
                  f'        {weight_ports}',
                  f'        .out_valid(valid_{index}), .products(result_{index})', '    );']
        for i in range(tr):
            for j in range(tc):
                lines.append(f'    assign products[{((y+i)*c+x+j)*pw} +: {pw}] = result_{index}[{(i*tc+j)*pw} +: {pw}];')
        if index:
            lines += ['`ifndef SYNTHESIS', '    always @(posedge clk) begin',
                      f'        if (!rst && (valid_{index} !== valid_0)) begin',
                      '            $fatal(1, "array tile valid mismatch");', '        end', '    end', '`endif']
    if wb == 8:
        lines += ['`ifndef SYNTHESIS', '    always @(posedge clk) begin',
                  f"        if (!rst && ce && in_valid && w_signed !== {{{c}{{1'b1}}}})",
                  '            $fatal(1, "W8 input requires signed weights in every column");',
                  '    end', '`endif']
    lines += ['    assign out_valid = valid_0;', 'endmodule', '`default_nettype wire', '']
    (directory/f'{name}.sv').write_text('\n'.join(lines))


def emit_mac(spec, directory):
    wb, r, c, core = (spec[k] for k in ('wb', 'r', 'c', 'name'))
    name = core+'_mac'
    baseports = ports(wb, r, c).split('    output wire out_valid')[0]
    text = header(name)+f'''module {name} (
{baseports}    input wire [{r*5-1}:0] act_shift, // E1 activation bit weight per row.
    output wire out_valid, // E5 accumulator retirement pulse.
    output wire [{r*c*32-1}:0] sums // Signed32 per physical BG output lane.
);
    wire product_valid;
    wire [{r*c*(wb+3)-1}:0] products;
    {core} u_product_array (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid), .d(d),
        .token_sign(token_sign), .w(w), .w_signed(w_signed),
        .out_valid(product_valid), .products(products)
    );
    bg_pe_accumulate #(.R({r}), .C({c}), .PW({wb+3})) u_bg_pe_accumulate (
        .clk(clk), .rst(rst), .ce(ce), .product_valid(product_valid),
        .products(products), .act_shift(act_shift),
        .commit_valid(out_valid), .sums(sums)
    );
endmodule
`default_nettype wire
'''
    (directory/f'{name}.sv').write_text(text)


def emit_mixed(spec, directory, full=False):
    wb, r, c, core = (spec[k] for k in ('wb', 'r', 'c', 'name'))
    name = core+('_full' if full else '_mix')
    text = header(name)+f'''module {name} (
    input wire clk, // Core clock.
    input wire rst, // Synchronous reset/abort.
    input wire ce, // Hold complete pipeline when low.
    input wire in_valid, // One packet on an enabled edge.
    input wire [{2*r-1}:0] bg, // Already-complemented 2-bit activation BGs.
    input wire [{r-1}:0] token_sign, // Original activation signs.
    input wire [{r-1}:0] is_lsb, // Lowest activation BG flag per row.
    input wire weight_int4, // W4=1/W8=0; can change per packet in this test core.
    input wire [{8*(c//max(1, 4//wb))-1}:0] weights, // Independent weights, one per byte.
    output wire out_valid, // E4 valid; products and mode hold with ce=0.
    output wire out_weight_int4, // E4 precision tag for downstream BG merge.
    output wire [{r*c*(wb+3)-1}:0] products // Signed BG partial products, no weight merge.
);
    wire [{3*r-1}:0] d;
    wire [{wb*c-1}:0] w;
    wire [{c-1}:0] w_signed;
    wire [{3*c-1}:0] unused_shift;
    reg [3:0] mode_q;
    genvar row;
    generate
        for (row=0; row<{r}; row=row+1) begin : g_compensate
            assign d[row*3 +: 3] = {{1'b0, bg[row*2 +: 2]}} +
                {{2'b00, (token_sign[row] && is_lsb[row])}};
        end
    endgenerate
    always @(posedge clk) begin
        if (rst) begin
            mode_q <= 4'd0;
        end else if (ce) begin
            mode_q <= {{mode_q[2:0], weight_int4}};
        end
    end
    assign out_weight_int4 = mode_q[3];
    bg_pe_weight_split #(.WB({wb}), .DIGITS({c})) u_bg_pe_weight_split (
        .weight_int4(weight_int4), .weights(weights), .w(w),
        .w_signed(w_signed), .weight_shift(unused_shift)
    );
    {core} u_product_array (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid), .d(d),
        .token_sign(token_sign), .w(w), .w_signed(w_signed),
        .out_valid(out_valid), .products(products)
    );
endmodule
`default_nettype wire
'''
    if full:
        text = text.replace(
            '    output wire out_valid, // E4 valid; products and mode hold with ce=0.\n'
            '    output wire out_weight_int4, // E4 precision tag for downstream BG merge.\n'
            f'    output wire [{r*c*(wb+3)-1}:0] products // Signed BG partial products, no weight merge.',
            f'    input wire [{5*r-1}:0] act_shift, // Activation bit weight at E1.\n'
            '    output wire out_valid, // E5 accumulator retirement pulse.\n'
            f'    output wire [{32*r*c-1}:0] sums // Signed32 per BG lane; weight merge excluded.')
        text = text.replace('    reg [3:0] mode_q;',
                            f'    wire [{r*c*(wb+3)-1}:0] products;\n    wire product_valid;')
        start = text.index('    always @(posedge clk) begin')
        end = text.index('    bg_pe_weight_split', start)
        text = text[:start]+text[end:]
        text = text.replace('.out_valid(out_valid), .products(products)',
                            '.out_valid(product_valid), .products(products)')
        text = text.replace('endmodule', f'''    bg_pe_accumulate #(.R({r}), .C({c}), .PW({wb+3})) u_bg_pe_accumulate (
        .clk(clk), .rst(rst), .ce(ce), .product_valid(product_valid),
        .products(products), .act_shift(act_shift), .commit_valid(out_valid), .sums(sums)
    );
endmodule''')
    (directory/f'{name}.sv').write_text(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=HERE/'out/generated')
    parser.add_argument('--all-compositions', action='store_true')
    parser.add_argument('--gate-all', action='store_true')
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    specs = catalog(args.all_compositions)
    if args.gate_all:
        specs += [dict(s, name=s['name']+'_g', gate=1) for s in specs if s['wb'] != 8]
    else:
        specs += [dict(s, name=s['name']+'_g', gate=1) for s in specs
                  if s['wb'] != 8 and s['r'] == 8 and s['c'] == 256 and s['strategy'] in ('soft', 'p4_4', 'p2_2_2_2', 'r2c5')]
    for s in specs:
        emit_case(s, args.out)
        s['top'] = s['name']
        s['boundary'] = 'products'
    complete = list(specs)
    for s in specs:
        if s['scope'] == 'array':
            emit_mac(s, args.out)
            complete.append(dict(s, name=s['name']+'_mac', top=s['name']+'_mac', boundary='accumulate', core=s['name']))
            emit_mixed(s, args.out)
            complete.append(dict(s, name=s['name']+'_mix', top=s['name']+'_mix', boundary='mixed', core=s['name']))
            emit_mixed(s, args.out, full=True)
            complete.append(dict(s, name=s['name']+'_full', top=s['name']+'_full', boundary='full', core=s['name']))
    sources = [Path(__file__), *sorted((ROOT/'rtl/bg_pe').glob('*.sv')), *legacy_sources()]
    hashes = {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sources}
    manifest = dict(schema=1, capacity_unit='BG partial products per cycle', source_sha256=hashes,
                    all_compositions=args.all_compositions, layouts=layouts(), cases=complete)
    (args.out/'manifest.json').write_text(json.dumps(manifest, indent=2)+'\n')
    with (args.out/'cases.tsv').open('w') as f:
        for s in complete:
            f.write('\t'.join(map(str, (s['name'], s['scope'], s['boundary'], s['wb'], s['r'], s['c'],
                                      s['products_per_cycle'], s['expected_dsp'], s['soft_products'],
                                      s['gate'], s.get('core', '-'))))+'\n')
    print(f"Generated {len(complete)} tops ({len(specs)} product arrays) in {args.out}")


if __name__ == '__main__':
    main()
