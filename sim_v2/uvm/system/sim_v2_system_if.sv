`timescale 1ns/1ps
// Sole sampling domain: values immediately before the accepting rising edge.
interface sim_v2_system_if(input logic clk);
  logic rst = 1'b1;
  logic load_valid = 1'b0;
  wire load_ready;
  logic [161:0] load_payload = '0;
  wire load_rsp_valid;
  logic load_rsp_ready = 1'b0;
  wire [25:0] load_rsp_payload;
  logic cmd_valid = 1'b0;
  wire cmd_ready;
  logic [127:0] cmd_payload = '0;
  wire out_valid;
  logic out_ready = 1'b0;
  wire [90:0] out_payload;
  wire status_valid;
  logic status_ready = 1'b0;
  wire [279:0] status_payload;
  wire busy;
  clocking sample_cb @(posedge clk);
    default input #1step;
    input rst, load_valid, load_ready, load_payload;
    input load_rsp_valid, load_rsp_ready, load_rsp_payload;
    input cmd_valid, cmd_ready, cmd_payload;
    input out_valid, out_ready, out_payload;
    input status_valid, status_ready, status_payload, busy;
  endclocking
endinterface
