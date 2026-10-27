// Include inside a testbench containing bsc_accel_v2 dut.
// Only channel wires/module ports are observed; no RTL state encodings.
v2_rv_assertions #(.WIDTH(`V2_LOAD_W_TOTAL)) check_load (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.load_valid), .ready(dut.load_ready),
    .payload(dut.load_payload)
);
v2_rv_assertions #(.WIDTH(`V2_LOAD_RSP_W)) check_load_rsp (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.load_rsp_valid), .ready(dut.load_rsp_ready),
    .payload(dut.load_rsp_payload)
);
v2_rv_assertions #(.WIDTH(`V2_CMD_W)) check_cmd (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.cmd_valid), .ready(dut.cmd_ready),
    .payload(dut.cmd_payload)
);
v2_rv_assertions #(.WIDTH(`V2_OUT_W)) check_out (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.out_valid), .ready(dut.out_ready),
    .payload(dut.out_payload)
);
v2_rv_assertions #(.WIDTH(`V2_STATUS_W)) check_status (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.status_valid), .ready(dut.status_ready),
    .payload(dut.status_payload)
);
v2_rv_assertions #(.WIDTH(`V2_TILE_META_W)) check_act_req (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.act_req_valid), .ready(dut.act_req_ready),
    .payload(dut.act_req_payload)
);
v2_rv_assertions #(.WIDTH(`V2_ACT_RSP_W)) check_act_rsp (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.act_rsp_valid), .ready(dut.act_rsp_ready),
    .payload(dut.act_rsp_payload)
);
v2_rv_assertions #(.WIDTH(`V2_DESC_W)) check_desc (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.desc_valid), .ready(dut.desc_ready),
    .payload(dut.desc_payload)
);
v2_rv_assertions #(.WIDTH(`V2_ISSUE_W)) check_issue (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.issue_valid), .ready(dut.issue_ready),
    .payload(dut.issue_payload)
);
v2_rv_assertions #(.WIDTH(`V2_W_REQ_W)) check_w_req (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.w_req_valid), .ready(dut.w_req_ready),
    .payload(dut.w_req_payload)
);
v2_rv_assertions #(.WIDTH(`V2_W_RSP_W)) check_w_rsp (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.w_rsp_valid), .ready(dut.w_rsp_ready),
    .payload(dut.w_rsp_payload)
);
v2_rv_assertions #(.WIDTH(`V2_MAC_W)) check_mac (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.mac_valid), .ready(dut.mac_ready),
    .payload(dut.mac_payload)
);
v2_rv_assertions #(.WIDTH(`V2_QIN_W)) check_qin (
    .clk(dut.clk), .rst(dut.rst),
    .valid(dut.qin_valid), .ready(dut.qin_ready),
    .payload(dut.qin_payload)
);
v2_core_accounting check_accounting (
    .clk(dut.clk), .rst(dut.rst), .start(dut.start),
    .context_i(dut.job_context), .qtable(dut.qtable),
    .cmd_fire(dut.cmd_valid && dut.cmd_ready),
    .status_fire(dut.status_valid && dut.status_ready),
    .act_req_fire(dut.act_req_valid && dut.act_req_ready),
    .act_rsp_fire(dut.act_rsp_valid && dut.act_rsp_ready),
    .w_req_fire(dut.w_req_valid && dut.w_req_ready),
    .w_rsp_fire(dut.w_rsp_valid && dut.w_rsp_ready),
    .issue_fire(dut.issue_fire),
    .mac_fire(dut.mac_valid && dut.mac_ready),
    .mac_retire(dut.mac_retire_valid),
    .desc_fire(dut.desc_valid && dut.desc_ready),
    .tile_closed(dut.tile_issued_valid),
    .final_tile(dut.tile_issued_payload[26]),
    .release_valid(dut.release_valid),
    .emit_enable(dut.emit_enable)
);
