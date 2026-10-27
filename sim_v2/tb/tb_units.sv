`timescale 1ns/1ps
module tb_units;
  import uvm_pkg::*;
  import v2_units_pkg::*;
  logic clk = 0;
  always #5ns clk = ~clk;
  v2_units_if vif(clk);
  job_controller dut_ctl (
    .clk(clk),
    .rst(vif.rst),
    .cmd_valid(vif.ctl_cmd_valid),
    .cmd_ready(vif.ctl_cmd_ready),
    .cmd_payload(vif.ctl_cmd_payload),
    .status_valid(vif.ctl_status_valid),
    .status_ready(vif.ctl_status_ready),
    .status_payload(vif.ctl_status_payload),
    .load_valid(vif.ctl_load_valid),
    .load_idle(vif.ctl_load_idle),
    .load_enable(vif.ctl_load_enable),
    .busy(vif.ctl_busy),
    .qtable(vif.ctl_qtable),
    .context_o(vif.ctl_context),
    .start(vif.ctl_start),
    .run_enable(vif.ctl_run_enable),
    .mac_enable(vif.ctl_mac_enable),
    .emit_enable(vif.ctl_emit_enable),
    .tile_issued_valid(vif.ctl_tile_issued_valid),
    .tile_issued_payload(vif.ctl_tile_issued),
    .issue_fire(vif.ctl_issue_fire),
    .mac_retire(vif.ctl_mac_retire),
    .join_empty(vif.ctl_join_empty),
    .pipe_empty(vif.ctl_pipe_empty),
    .frontend_idle(vif.ctl_frontend_idle),
    .out_fire(vif.ctl_out_fire),
    .out_last(vif.ctl_out_last),
    .out_stall(vif.ctl_out_stall)
  );
  operand_store dut_store (
    .clk(clk),
    .rst(vif.rst),
    .load_valid(vif.store_load_valid),
    .load_ready(vif.store_load_ready),
    .load_payload(vif.store_load_payload),
    .load_rsp_valid(vif.store_load_rsp_valid),
    .load_rsp_ready(vif.store_load_rsp_ready),
    .load_rsp_payload(vif.store_load_rsp_payload),
    .load_enable(vif.store_load_enable),
    .load_idle(vif.store_load_idle),
    .act_req_valid(vif.store_act_req_valid),
    .act_req_ready(vif.store_act_req_ready),
    .act_req_payload(vif.store_act_req_payload),
    .act_rsp_valid(vif.store_act_rsp_valid),
    .act_rsp_ready(vif.store_act_rsp_ready),
    .act_rsp_payload(vif.store_act_rsp_payload),
    .w_req_valid(vif.store_w_req_valid),
    .w_req_ready(vif.store_w_req_ready),
    .w_req_payload(vif.store_w_req_payload),
    .w_rsp_valid(vif.store_w_rsp_valid),
    .w_rsp_ready(vif.store_w_rsp_ready),
    .w_rsp_payload(vif.store_w_rsp_payload),
    .qtable(vif.store_qtable)
  );
  bsc_frontend dut_front (
    .clk(clk),
    .rst(vif.rst),
    .context_i(vif.front_context),
    .start(vif.front_start),
    .run_enable(vif.front_run_enable),
    .act_req_valid(vif.front_act_req_valid),
    .act_req_ready(vif.front_act_req_ready),
    .act_req_payload(vif.front_act_req_payload),
    .act_rsp_valid(vif.front_act_rsp_valid),
    .act_rsp_ready(vif.front_act_rsp_ready),
    .act_rsp_payload(vif.front_act_rsp_payload),
    .desc_valid(vif.front_desc_valid),
    .desc_ready(vif.front_desc_ready),
    .desc_payload(vif.front_desc_payload),
    .release_valid(vif.front_release_valid),
    .release_payload(vif.front_release_payload),
    .lookup_bank(vif.front_lookup_bank),
    .lookup_k(vif.front_lookup_k),
    .lookup_bg(vif.front_lookup_bg),
    .lookup_sign(vif.front_lookup_sign),
    .frontend_idle(vif.front_frontend_idle)
  );
  bsc_prepare_bank dut_bank (
    .clk(clk),
    .rst(vif.rst),
    .reserve(vif.bank_reserve),
    .reserve_meta(vif.bank_reserve_meta),
    .skip_enable(vif.bank_skip_enable),
    .tile_valid(vif.bank_tile_valid),
    .tile_ready(vif.bank_tile_ready),
    .tile_payload(vif.bank_tile_payload),
    .desc_valid(vif.bank_desc_valid),
    .desc_ready(vif.bank_desc_ready),
    .desc_payload(vif.bank_desc_payload),
    .release_i(vif.bank_release),
    .lookup_k(vif.bank_lookup_k),
    .lookup_bg(vif.bank_lookup_bg),
    .lookup_sign(vif.bank_lookup_sign),
    .free(vif.bank_free)
  );
  bsc_zero_mask dut_mask (
    .raw_bg(vif.mask_raw_bg),
    .sign(vif.mask_sign),
    .token_mask(vif.mask_token_mask),
    .k_mask(vif.mask_k_mask),
    .bg_index(vif.mask_bg_index),
    .skip_enable(vif.mask_skip_enable),
    .normalized_bg(vif.mask_normalized_bg),
    .masked_sign(vif.mask_masked_sign),
    .keep(vif.mask_keep),
    .rank(vif.mask_rank),
    .edn(vif.mask_edn)
  );
  bsc_addr_compact dut_compact (
    .keep(vif.compact_keep),
    .rank(vif.compact_rank),
    .addr_list(vif.compact_addr_list)
  );
  sparse_issue dut_issue (
    .clk(clk),
    .rst(vif.rst),
    .start(vif.issue_start),
    .run_enable(vif.issue_run_enable),
    .desc_valid(vif.issue_desc_valid),
    .desc_ready(vif.issue_desc_ready),
    .desc_payload(vif.issue_desc_payload),
    .lookup_bank(vif.issue_lookup_bank),
    .lookup_k(vif.issue_lookup_k),
    .lookup_bg(vif.issue_lookup_bg),
    .lookup_sign(vif.issue_lookup_sign),
    .issue_valid(vif.issue_issue_valid),
    .issue_ready(vif.issue_issue_ready),
    .issue_payload(vif.issue_issue_payload),
    .release_valid(vif.issue_release_valid),
    .release_payload(vif.issue_release_payload),
    .tile_issued_valid(vif.issue_tile_issued_valid),
    .tile_issued_payload(vif.issue_tile_issued_payload)
  );
  operand_join dut_join (
    .clk(clk),
    .rst(vif.rst),
    .context_i(vif.join_context),
    .start(vif.join_start),
    .issue_valid(vif.join_issue_valid),
    .issue_ready(vif.join_issue_ready),
    .issue_payload(vif.join_issue_payload),
    .w_req_valid(vif.join_w_req_valid),
    .w_req_ready(vif.join_w_req_ready),
    .w_req_payload(vif.join_w_req_payload),
    .w_rsp_valid(vif.join_w_rsp_valid),
    .w_rsp_ready(vif.join_w_rsp_ready),
    .w_rsp_payload(vif.join_w_rsp_payload),
    .mac_valid(vif.join_mac_valid),
    .mac_ready(vif.join_mac_ready),
    .mac_payload(vif.join_mac_payload),
    .issue_fire(vif.join_issue_fire),
    .join_empty(vif.join_join_empty)
  );
  dsp_mac_array dut_array (
    .clk(clk),
    .rst(vif.rst),
    .context_i(vif.array_context),
    .start(vif.array_start),
    .mac_enable(vif.array_mac_enable),
    .mac_valid(vif.array_mac_valid),
    .mac_ready(vif.array_mac_ready),
    .mac_payload(vif.array_mac_payload),
    .mac_retire_valid(vif.array_mac_retire_valid),
    .mac_retire_payload(vif.array_mac_retire_payload),
    .pipe_empty(vif.array_pipe_empty),
    .sum_tile(vif.array_sum_tile)
  );
  result_reader dut_reader (
    .clk(clk),
    .rst(vif.rst),
    .context_i(vif.reader_context),
    .start(vif.reader_start),
    .emit_enable(vif.reader_emit_enable),
    .sum_tile(vif.reader_sum_tile),
    .qtable(vif.reader_qtable),
    .qin_valid(vif.reader_qin_valid),
    .qin_ready(vif.reader_qin_ready),
    .qin_payload(vif.reader_qin_payload),
    .reader_empty(vif.reader_reader_empty)
  );
  pot_quantizer dut_quant (
    .clk(clk),
    .rst(vif.rst),
    .in_valid(vif.quant_in_valid),
    .in_ready(vif.quant_in_ready),
    .in_acc(vif.quant_in_acc),
    .in_bias(vif.quant_in_bias),
    .in_scale_exp(vif.quant_in_scale_exp),
    .in_out_int4(vif.quant_in_out_int4),
    .in_meta(vif.quant_in_meta),
    .out_valid(vif.quant_out_valid),
    .out_ready(vif.quant_out_ready),
    .out_q(vif.quant_out_q),
    .out_saturated(vif.quant_out_saturated),
    .out_meta(vif.quant_out_meta)
  );
// Shared output stability checks for each standalone unit.
  v2_rv_assertions #(.WIDTH(`V2_STATUS_W)) check_ctl_status (
    .clk(clk), .rst(vif.rst),
    .valid(vif.ctl_status_valid), .ready(vif.ctl_status_ready),
    .payload(vif.ctl_status_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_LOAD_RSP_W)) check_store_load_rsp (
    .clk(clk), .rst(vif.rst),
    .valid(vif.store_load_rsp_valid), .ready(vif.store_load_rsp_ready),
    .payload(vif.store_load_rsp_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_ACT_RSP_W)) check_store_act_rsp (
    .clk(clk), .rst(vif.rst),
    .valid(vif.store_act_rsp_valid), .ready(vif.store_act_rsp_ready),
    .payload(vif.store_act_rsp_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_W_RSP_W)) check_store_w_rsp (
    .clk(clk), .rst(vif.rst),
    .valid(vif.store_w_rsp_valid), .ready(vif.store_w_rsp_ready),
    .payload(vif.store_w_rsp_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_TILE_META_W)) check_front_act_req (
    .clk(clk), .rst(vif.rst || vif.front_start),
    .valid(vif.front_act_req_valid), .ready(vif.front_act_req_ready),
    .payload(vif.front_act_req_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_DESC_W)) check_front_desc (
    .clk(clk), .rst(vif.rst || vif.front_start),
    .valid(vif.front_desc_valid), .ready(vif.front_desc_ready),
    .payload(vif.front_desc_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_DESC_W)) check_bank_desc (
    .clk(clk), .rst(vif.rst),
    .valid(vif.bank_desc_valid), .ready(vif.bank_desc_ready),
    .payload(vif.bank_desc_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_ISSUE_W)) check_issue_issue (
    .clk(clk), .rst(vif.rst || vif.issue_start),
    .valid(vif.issue_issue_valid), .ready(vif.issue_issue_ready),
    .payload(vif.issue_issue_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_W_REQ_W)) check_join_w_req (
    .clk(clk), .rst(vif.rst || vif.join_start),
    .valid(vif.join_w_req_valid), .ready(vif.join_w_req_ready),
    .payload(vif.join_w_req_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_MAC_W)) check_join_mac (
    .clk(clk), .rst(vif.rst || vif.join_start),
    .valid(vif.join_mac_valid), .ready(vif.join_mac_ready),
    .payload(vif.join_mac_payload)
  );
  v2_rv_assertions #(.WIDTH(`V2_QIN_W)) check_reader_qin (
    .clk(clk), .rst(vif.rst || vif.reader_start),
    .valid(vif.reader_qin_valid), .ready(vif.reader_qin_ready),
    .payload(vif.reader_qin_payload)
  );
  initial begin
    vif.initialize();
    uvm_config_db#(virtual v2_units_if)::set(null, "*", "vif", vif);
    run_test();
  end
  initial begin
    #20ms; $fatal(1, "sim_v2 unit watchdog: test did not finish");
  end
endmodule
