"""Bind the replay driver to the actual source/sink FFs of the routed fixture."""
import re


def launch_signals(ia_window):
    return {
        'rst': (1,'rst'), 'act_we': (1,'act_we'), 'weight_we': (1,'weight_write' if ia_window else 'act_we'),
        'act_bank': (1,'tile_bank'), 'weight_bank': (1,'tile_bank'),
        'act_addr': (14,'ia_addr'), 'weight_addr': (12,'w_addr'),
        'act_data': (1024 if ia_window else 64,'act_data'), 'weight_data': (1024,'weight_data'),
        'cfg_we': (1,'cfg_we'), 'cfg_col': (8,'cfg_col'), 'cfg_exp': (7,'zero_exp'),
        'compute': (1,'compute'), 'first_tile': (1,'first_tile'),
        'compute_bank': (23,'compute_bank'), 'digit_cmd': (4,'digits'),
        'k_last': (10,'last_k'), 'skip_enable': (1,'skip_enable'),
        'drain': (1,'drain'), 'out_ready': (1, 'sink_ready' if ia_window else "1'b1"),
    }


def write_adapter(netlist, dest, *, ia_window=False):
    launch = launch_signals(ia_window)
    capture = {s:(1,s) for s in ('cmd_ready','compute_done','drain_done','issue_valid','out_valid')}
    capture.update(out_row=(3,'out_row'), out_col=(8,'out_col'), out_acc=(2048,'out_acc_vec'),
                   out_fp32=(2048,'out_fp32_vec'), out_flags=(65,'flags'))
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
        for name,group,field,index,suffix in pattern.findall(''.join(lines)):
            if suffix and not re.fullmatch(r'(?:_(?:replica|rep)(?:_+\d+)?)+',suffix):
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
                if ia_window and width > 1:
                    # A force on a bit-select can sample only once in Icarus.
                    # A continuous scalar net also drives every physical replica.
                    source = f'replay_{field}_{bit}'
                    if (group,field,bit) not in seen:
                        f.write(f'wire {source} = {signal};\n')
                    signal = source
                f.write(f'initial force {pin}.Q = {signal};\n')
            else:
                # The D pin exposes the handshake in the same cycle as the RTL TB.
                f.write(f'assign {signal} = {pin}.D;\n')
            seen.add((group,field,bit))
    expected = {(group,key,i) for group,fields in [('launch',launch),('capture',capture)]
                for key,(width,_) in fields.items() for i in range(width)}
    if expected-seen:
        raise ValueError(f'missing fixture FFs in {netlist}: {sorted(expected-seen)[:12]}')


def wire_window_netlist(exported, dest):
    """Feed the original routed core at its transaction ports in XSim.

    Only the registered parent instance changes. Keep its clock tree, physical
    sinks, and any implementation-only pins wired as exported. The replay FF
    adapter still drives replicated paths that bypass a logical boundary pin.
    """
    source = exported.read_text()
    parent = re.search(r'^[ \t]*module\s+v2_resident_registered\b.*?^[ \t]*endmodule\b',
                       source, re.MULTILINE | re.DOTALL)
    if not parent:
        raise ValueError('missing registered parent in routed netlist')
    instance = re.search(r'^[ \t]*(\\\S+|[\w$]+)\s+u_dut\s*\((.*?)\)\s*;', parent[0],
                         re.MULTILINE | re.DOTALL)
    if not instance:
        raise ValueError('missing routed u_dut instance in registered parent')
    # Vivado emits non-ANSI Verilog port declarations. Honor physical bus
    # bounds, e.g. act_addr[13:4], when wiring the logical TB vector.
    child = re.search(r'^[ \t]*module\s+' + re.escape(instance[1]) + r'(?=[\s(#;]).*?^[ \t]*endmodule\b',
                      source, re.MULTILINE | re.DOTALL)
    if not child:
        raise ValueError(f'missing module definition for {instance[1]}')
    inputs = re.findall(r'^\s*input\s+(?:wire\s+)?(?:signed\s+)?'
                        r'(?:\[\s*(\d+)\s*:\s*(\d+)\s*\])?\s*(\w+)\s*;',
                        child[0], re.MULTILINE)
    ports = {name: (left, right) for left, right, name in inputs}
    signals = launch_signals(True)
    del signals['digit_cmd']
    signals.update(digit_plane=(2, 'digit_plane'), weight_code=(2, 'digit_plane'))
    # Both data buses carry independent bits. Losing either boundary would
    # silently revert the data path to register-name-based injection.
    if not {'act_data', 'weight_data'} <= ports.keys():
        raise ValueError('missing routed operand input declaration(s)')
    connections = instance[2]
    for port, (width, signal) in signals.items():
        pattern = r'(\.' + port + r'\s*\()([^()]*)(\))'
        if port not in ports:
            if re.search(r'\.' + port + r'\s*\(', connections):
                raise ValueError(f'unsupported routed input declaration for {port}')
            continue  # synthesis can trim unused command ports
        left, right = ports[port]
        signal = 'tb_bw.' + signal
        if left:
            if not 0 <= int(right) <= int(left) < width:
                raise ValueError(f'unexpected routed input range {port}[{left}:{right}]')
            if (int(left), int(right)) != (width - 1, 0):
                signal += f'[{left}:{right}]'
        connections, count = re.subn(pattern, lambda m: m[1] + signal + m[3], connections)
        if count != 1:
            raise ValueError(f'expected one connection to {instance[1]}.{port}, found {count}')
    start = parent.start() + instance.start(2)
    end = parent.start() + instance.end(2)
    with dest.open('w') as output:
        output.write(source[:start])
        output.write(connections)
        output.write(source[end:])
