typedef enum {V2_RESET, V2_LOAD, V2_CMD, V2_CMD_ONLY, V2_LOAD_CMD_RACE, V2_CMD_RESET_OUT, V2_CMD_RESET_STATUS, V2_IDLE} v2_operation_e;

class v2_host_item extends uvm_sequence_item;
  `uvm_object_utils(v2_host_item)
  v2_operation_e operation = V2_IDLE;
  bit [161:0] load_payload;
  bit [127:0] cmd_payload;
  int unsigned cycles = 1;
  function new(string name="v2_host_item"); super.new(name); endfunction
endclass

class v2_cycle extends uvm_sequence_item;
  `uvm_object_utils(v2_cycle)
  longint unsigned cycle;
  logic rst, load_valid, load_ready, load_rsp_valid, load_rsp_ready;
  logic cmd_valid, cmd_ready, out_valid, out_ready, status_valid, status_ready, busy;
  logic [161:0] load_payload;
  logic [25:0] load_rsp_payload;
  logic [127:0] cmd_payload;
  logic [90:0] out_payload;
  logic [279:0] status_payload;
  function new(string name="v2_cycle"); super.new(name); endfunction
endclass

class v2_system_cfg extends uvm_object;
  `uvm_object_utils(v2_system_cfg)
  int unsigned timeout_cycles = 250000;
  int unsigned source_gap_max = 2;
  int unsigned sink_stall_percent = 35;
  int unsigned sink_stall_max = 12;
  int unsigned min_completed_jobs = 1;
  int unsigned min_cancelled_jobs = 0;
  function new(string name="v2_system_cfg"); super.new(name); endfunction
endclass

typedef uvm_sequencer #(v2_host_item) v2_host_sequencer;
