"""Specialize only simulation copies of the VC709 J1 example and routed netlist."""
from pathlib import Path
import os
import re

src = Path(__file__).resolve().parent
m = Path(os.environ['M'])/'example_design/sim'
board = Path(os.environ['D'])
s = Path('full.v').read_text()
begin = s.index('module mig_j1\n')
end = s.index('module mm_tile_ram\n')
assert all(mod.startswith("mig_j1") for mod in re.findall(r'^module (\S+)',s[begin:end],re.M))
# The extra output of the physical MIG is a duplicate FF of WREADY.
for name in ['wready_reg','wready_reg_replica']:
    ff = s.split('\n    '+name+'\n',1)[1].split(');',1)[0]
    assert all(x in ff for x in ['.C(wready_reg_1)', ".CE(1'b1)", '.D(wready_i_1_n_0)', '.R(areset_d1)'])
assert 'assign wready_reg_0_repN_alias = wready_reg_0_repN;' in s
# The routed writer's output port is undriven. Tap the LUT driving its
# internal FIFO and reject a different mapping instead of sampling a stale pin.
writer = s.split('\nmodule v31_write\n', 1)[1].split('\nendmodule', 1)[0]
if not re.search(r"LUT4\s*#\(\s*\.INIT\(16'h0008\)\)\s+memory_i_9\s*"
                 r"\(\.I0\(memory_i_29_n_0\),\s*\.I1\(left_reg__0\[0\]\),\s*"
                 r"\.I2\(left_reg__0\[1\]\),\s*\.I3\(left_reg__0\[2\]\),\s*"
                 r"\.O\(\\\^s_axi_wlast\s+\)\);", writer):
    raise RuntimeError("Unexpected WLAST driver in routed v31_write")
assert re.search(r'\bissue_valid_reg\s+\(\.C\(ui_clk\)[^;]*\.Q\(D\)',s)
s = s[:begin] + s[end:]
# Restore the original constant AXI sidebands, while keeping all replicated resets,
# boundary logic, UART, and the complete routed system_i hierarchy.
top = (board/'prepared_rtl/v41_vc709.sv').read_text()
instance = top[top.index('    mig_j1 memory ('):top.index('endmodule')]
instance = instance.replace('.sys_rst(sys_rst)', '.sys_rst(sys_rst_IBUF)')
a = s.index('  mig_j1 memory\n')
b = s.index(');',a)+2
assert '.wready_reg_0_repN_alias(' in s[a:b]
s = s[:a] + """  wire [1:0] rresp, bresp;
  wire bid;
  wire wlast = system_i.writer.memory_i_9.O;
  assign araddr[4:0] = 5'b0;
  assign awaddr[4:0] = 5'b0;
  assign wready_reg_0_repN_alias = wready;
""" + instance + s[b:]
Path('mixed.v').write_text(s)

# J1 example provides the pin delays, 8 memories, clock and reset.
tb = (m/'sim_tb_top.v').read_text()
tb = tb[:tb.index('  example_top #')]+'  v41_vc709 dut'+tb[tb.index('   u_ip_top')+len('   u_ip_top'):]
tb = tb[:tb.rindex('endgenerate')+len('endgenerate')]
tb = re.sub(r'^\s*\.(?:init_calib_complete|tg_compare_error)\s*\(.*$', '',tb,flags=re.M)
tb = tb.replace('  v41_vc709 dut', '  reg uart_in = 1;\n  v41_vc709 dut')
tb = tb.replace('.sys_rst             (sys_rst)', '.uart_rxd(uart_in), .sys_rst(sys_rst)')
assert tb.count('.uart_rxd(uart_in)') == 1
tb += '\nassign init_calib_complete=dut.calibrated;\n'
tb += (src/'monitor.svh').read_text()
for action in ('write','read'):
    cases = '\n'.join(f'{i}: mem_rnk[0].gen_mem[{i}].u_comp_ddr3.memory_{action}(addr[31:29],addr[28:13],addr[12:3],lane);'
                      for i in range(8))
    tb = tb.replace('// DDR_'+action, cases)
Path('tb.sv').write_text(tb)

# Only the local simulation model is changed. Use an associative index to
# avoid quadratic lookup cost and allow the largest 74,752-burst image.
s = (m/'ddr3_model.sv').read_text()
i = s.index('    function get_index;')
j = s.index('    endfunction', i)
s = s[:i]+"""    integer lookup [bit [MAX_BITS_PLACEHOLDER-1:0]];
    function get_index;
        input [MAX_BITS_PLACEHOLDER-1:0] addr;
        begin
            get_index=0;
            if (lookup.exists(addr)) begin
                memory_index=lookup[addr];
                if (memory_index<memory_used && address[memory_index]==addr) get_index=1;
            end
        end
""".replace('MAX_BITS_PLACEHOLDER',chr(96)+'MAX_BITS')+s[j:]
for idx in ['memory_used','i']:
    expr = 'addr' if idx=='memory_used' else 'address[memory_index]'
    old = f'address[{idx}] = {expr};'
    assert s.count(old) == 1
    s = s.replace(old, f'lookup[{expr}]={idx}; '+old)
Path('ddr.sv').write_text(s)
s = (m/'ddr3_model_parameters.vh').read_text()
s = re.sub(r'(parameter MEM_BITS\s*=\s*)15;',r'\g<1>17;',s)
s = re.sub(r'(parameter DEBUG\s*=\s*)1;',r'\g<1>0;',s)
Path('ddr3_model_parameters.vh').write_text(s)

