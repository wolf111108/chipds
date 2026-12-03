"""Bind the replay driver to the actual source/sink FFs of the routed fixture."""
import re


def write_adapter(netlist, dest, *, ia_window=False):
    # Only inspect the outer module. Physical optimization can replicate a launch FF.
    lines = []
    with netlist.open() as src:
        for line in src:
            if re.match(r'^\s*module\s+v2_resident_registered\b',line):
                break
        else:
            raise ValueError('missing registered fixture in simulation netlist')
        for line in src:
            if re.match(r'^\s*endmodule\b',line):
                break
            lines.append(line)
    joined = ''.join(lines)
    cmd_w = 24 if r'launch_q_reg[compute_bank][23]' in joined else 23
    row_w = 4 if r'capture_q_reg[out_row][3]' in joined else 3
    ia_bits = (1280 if r'launch_q_reg[act_data][1024]' in joined else 1024) if ia_window else (
        80 if r'launch_q_reg[act_data][64]' in joined else 64)
    launch = {
        'rst': (1,'rst'), 'act_we': (1,'act_we'), 'weight_we': (1,'weight_write' if ia_window else 'act_we'),
        'act_bank': (1,'tile_bank'), 'weight_bank': (1,'weight_tile_bank'),
        'act_addr': (14,'ia_addr'), 'weight_addr': (12,'w_addr'),
        'act_data': (ia_bits,'act_data'), 'weight_data': (1024,'weight_data'),
        'cfg_we': (1,'cfg_we'), 'cfg_col': (8,'cfg_col'), 'cfg_exp': (7,'zero_exp'),
        'compute': (1,'compute'), 'first_tile': (1,'first_tile'),
        'compute_bank': (cmd_w,'compute_bank'), 'digit_cmd': (4,'digits'),
        'k_last': (10,'last_k'), 'skip_enable': (1,'skip_enable'),
        'drain': (1,'drain'), 'out_ready': (1,"1'b1"),
    }
    capture = {s:(1,s) for s in ('cmd_ready','compute_done','drain_done','issue_valid','out_valid')}
    capture.update(out_row=(row_w,'out_row'), out_col=(8,'out_col'), out_acc=(2048,'out_acc_vec'),
                   out_fp32=(2048,'out_fp32_vec'), out_flags=(65,'flags'))
    pattern = re.compile(r'\\((launch|capture)_q_reg\[(\w+)\](?:\[(\d+)\])?([^\s]*))\s+\(')
    seen = set()
    with dest.open('w') as f:
        ia_addr = 'ia_write_k' if ia_window else 'tile_addr'
        f.write(f"""v2_resident_registered core(.sys_clk_p(clk),.sys_clk_n(~clk),.led_observe());
wire [13:0] ia_addr={ia_addr};
wire [11:0] w_addr=tile_addr;
wire [6:0] zero_exp=0;
wire [3:0] digits={{digit_plane,digit_plane}};
wire [9:0] last_k=K-1;
wire [64:0] flags;
assign {{out_lane_mask,out_last}}=flags;
""")
        for name,group,field,index,suffix in pattern.findall(joined):
            if suffix and not re.fullmatch(r'_(?:rep|replica)(?:_+\d+)?',suffix):
                continue
            if group=='capture' and suffix:
                continue
            width,signal = (launch if group=='launch' else capture)[field]
            bit = int(index or 0)
            if bit >= width:
                raise ValueError(f'unexpected fixture bit {name}')
            if width > 1:
                signal += f'[{bit}]'
            pin = f'core.\\{name} '
            if group=='launch':
                f.write(f'initial force {pin}.Q = {signal};\n')
            else:
                # The D pin exposes the handshake in the same cycle as the RTL TB.
                f.write(f'assign {signal} = {pin}.D;\n')
            seen.add((group,field,bit))
    expected = {(group,key,i) for group,fields in [('launch',launch),('capture',capture)]
                for key,(width,_) in fields.items() for i in range(width)}
    if expected-seen:
        raise ValueError(f'missing fixture FFs in {netlist}: {sorted(expected-seen)[:12]}')
