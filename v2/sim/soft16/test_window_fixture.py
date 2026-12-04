"""Regression for binding routed data/command ports across 8x256 and 10x256 fixtures."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from fixture import launch_signals, wire_registered_netlist, wire_window_netlist, write_adapter

NETLIST = """module pv_cell(clk, act_data, weight_data, act_addr, act_bank, weight_bank, compute_bank, extra, result);
  input clk;
  input [31:0]act_data;
  input [31:0] weight_data;
  input [13:4]act_addr;
  input [0:0]act_bank;
  input [0:0]weight_bank;
  input [23:0]compute_bank;
  input extra;
  output reg [101:0] result;
  always @(posedge clk) result <= {extra, weight_bank, compute_bank, act_bank, act_addr, act_data, weight_data, 1'b0};
endmodule
module v2_resident_registered(clk, result);
  input clk;
  output [101:0] result;
  pv_cell u_dut
    (.clk(clk), .act_data(tb_bw.weight_data), .weight_data(tb_bw.act_data),
     .act_addr(10'h0), .act_bank(1'b0), .weight_bank(1'b0), .compute_bank(24'h0),
     .extra(1'b1), .result(result));
endmodule
"""

TB = """module tb_bw;
  reg clk=0, tile_bank=1, weight_tile_bank=0;
  reg [23:0] compute_bank=24'ha55a3c;
  reg [13:0] ia_addr=14'h15a0;
  reg [31:0] act_data=32'h12345678, weight_data=32'hfedcba98;
  wire [101:0] result;
  v2_resident_registered core(clk, result);
  initial begin
    repeat (2) begin
      #1 clk=1;
      #1;
      if (result !== {1'b1, weight_tile_bank, compute_bank, tile_bank, ia_addr[13:4], act_data, weight_data, 1'b0})
        $fatal(1,"wrong operand binding");
      clk=0; tile_bank=~tile_bank; weight_tile_bank=~weight_tile_bank;
      compute_bank=~compute_bank; ia_addr=~ia_addr;
      act_data=~act_data; weight_data=~weight_data;
    end
    $display("PASS");
    $finish;
  end
endmodule
"""


class WindowFixtureTest(unittest.TestCase):
    def test_10x256_adapter_widths_and_runtime_k(self):
        capture = dict(cmd_ready=1, compute_done=1, drain_done=1, issue_valid=1, out_valid=1,
                       out_row=4, out_col=8, out_acc=2048, out_fp32=2048, out_flags=65)
        launch = {key: width for key, (width, _) in launch_signals(True, cmd_w=24, ia_bits=1280).items()}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            netlist = root / 'core.v'
            with netlist.open('w') as f:
                print('module v2_resident_registered;', file=f)
                for group, fields in [('launch', launch), ('capture', capture)]:
                    for name, width in fields.items():
                        for bit in range(width):
                            suffix = f'[{bit}]' if width > 1 else ''
                            print(f'  FDRE \\{group}_q_reg[{name}]{suffix} ();', file=f)
                print('  FDRE \\launch_q_reg[weight_data][0]_rep_replica_8 ();\nendmodule', file=f)
            fixture = root / 'fixture.svh'
            write_adapter(netlist, fixture, ia_window=True, runtime_k=True)
            text = fixture.read_text()
            self.assertIn("wire [9:0] last_k=10'(k-1);", text)
            self.assertIn("initial force core.\\launch_q_reg[weight_bank] .Q = weight_tile_bank;", text)
            self.assertIn("wire replay_compute_bank_23 = compute_bank[23];", text)
            self.assertIn("wire replay_act_data_1279 = act_data[1279];", text)
            self.assertIn("assign out_row[3] = core.\\capture_q_reg[out_row][3] .D;", text)
            self.assertEqual(text.count('wire replay_weight_data_0 = weight_data[0];'), 1)
            self.assertEqual(text.count('= replay_weight_data_0;'), 2)

    def test_wire_registered_netlist_rewires_ports_and_slices(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exported, bound = root / 'core.v', root / 'bound.v'
            exported.write_text(NETLIST)
            wire_registered_netlist(exported, bound, ia_window=True)
            rewired = bound.read_text()
            self.assertIn('.act_data(tb_bw.act_data[31:0])', rewired)
            self.assertIn('.weight_data(tb_bw.weight_data[31:0])', rewired)
            self.assertIn('.act_addr(tb_bw.ia_addr[13:4])', rewired)
            self.assertIn('.weight_bank(tb_bw.weight_tile_bank)', rewired)
            self.assertIn('.compute_bank(tb_bw.compute_bank)', rewired)
            self.assertIn('.extra(1\'b1)', rewired)

    @unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'requires Icarus Verilog')
    def test_bit_select_tracks_changes_on_all_replicas(self):
        capture = dict(cmd_ready=1, compute_done=1, drain_done=1, issue_valid=1, out_valid=1,
                       out_row=3, out_col=8, out_acc=2048, out_fp32=2048, out_flags=65)
        launch = {key: width for key, (width, _) in launch_signals(True, cmd_w=23, ia_bits=1024).items()}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            original = r'\launch_q_reg[weight_data][0]'
            replica = original + '_rep_replica_8'
            netlist = root / 'core.v'
            with netlist.open('w') as f:
                print('module v2_resident_registered;', file=f)
                for group, fields in [('launch', launch), ('capture', capture)]:
                    for name, width in fields.items():
                        for bit in range(width):
                            suffix = f'[{bit}]' if width > 1 else ''
                            print(f'  FDRE \\{group}_q_reg[{name}]{suffix} ();', file=f)
                print(f'  FDRE {replica} ();\nendmodule', file=f)
            fixture = root / 'fixture.svh'
            write_adapter(netlist, fixture, ia_window=True)
            drivers = [line for line in fixture.read_text().splitlines()
                       if original in line or line.startswith('wire replay_weight_data_0 =')]
            tb = f"""module FDRE(output Q); assign Q = 0; endmodule
module bank;
  FDRE {original} ();
  FDRE {replica} ();
endmodule
module tb_bw;
  bank core();
  reg [1023:0] weight_data=0;
  {chr(10).join(drivers)}
  initial begin
    repeat (4) begin
      #1 weight_data[0] = ~weight_data[0];
      #1;
      if (core.{original} .Q !== weight_data[0] || core.{replica} .Q !== weight_data[0])
        $fatal(1, "stale launch bit");
    end
  end
endmodule
"""
            (root / 'tb.sv').write_text(tb)
            subprocess.run(['iverilog', '-g2012', '-s', 'tb_bw', '-o', root / 'simv', root / 'tb.sv'], check=True)
            subprocess.run(['vvp', root / 'simv'], check=True)

    @unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'requires Icarus Verilog')
    def test_swapped_inputs_and_24bit_command(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            exported, bound = root / 'core.v', root / 'bound.v'
            exported.write_text(NETLIST)
            (root / 'tb.sv').write_text(TB)
            wire_window_netlist(exported, bound)
            self.assertEqual(exported.read_text(), NETLIST)
            for source in (exported, bound):
                subprocess.run(['iverilog', '-g2012', '-s', 'tb_bw', '-o', root / 'simv',
                                source, root / 'tb.sv'], check=True)
                run = subprocess.run(['vvp', root / 'simv'], capture_output=True, text=True)
                if source == exported:
                    self.assertNotEqual(run.returncode, 0)
                    self.assertIn('wrong operand binding', run.stdout)
                else:
                    self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                    self.assertIn('PASS', run.stdout.splitlines())


if __name__ == '__main__':
    unittest.main()
