`timescale 1ns/1ps
module tb_system;
  import uvm_pkg::*;
  import sim_v2_system_pkg::*;
  bit clk=0;
  always #5ns clk=~clk;
  sim_v2_system_if bus(clk);
`ifdef SIM_V2_MODEL_SELFTEST
  // Explicitly isolated oracle run. No RTL behavior is inferred from this mode.
  assign bus.load_ready=0;assign bus.load_rsp_valid=0;assign bus.load_rsp_payload='0;
  assign bus.cmd_ready=0;assign bus.out_valid=0;assign bus.out_payload='0;
  assign bus.status_valid=0;assign bus.status_payload='0;assign bus.busy=0;
`else
  bsc_accel_v2 dut(
    .clk(clk),.rst(bus.rst),.load_valid(bus.load_valid),.load_ready(bus.load_ready),.load_payload(bus.load_payload),
    .load_rsp_valid(bus.load_rsp_valid),.load_rsp_ready(bus.load_rsp_ready),.load_rsp_payload(bus.load_rsp_payload),
    .cmd_valid(bus.cmd_valid),.cmd_ready(bus.cmd_ready),.cmd_payload(bus.cmd_payload),
    .out_valid(bus.out_valid),.out_ready(bus.out_ready),.out_payload(bus.out_payload),
    .status_valid(bus.status_valid),.status_ready(bus.status_ready),.status_payload(bus.status_payload),.busy(bus.busy)
  );
  `include "v2_core_checks.svh"
`endif
  initial begin
    uvm_config_db#(virtual sim_v2_system_if)::set(null,"uvm_test_top.env.*","vif",bus);
    run_test();
  end
  initial begin
    if($test$plusargs("V2_WAVES")) begin $dumpfile("system.vcd");$dumpvars(0,tb_system);end
  end
endmodule
