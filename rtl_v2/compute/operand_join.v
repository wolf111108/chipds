// =====================================================================
// operand_join -- 4 槽环形表: BG 与 weight 响应按发射序配对成 mac 包
// Spec: docs/spec_v2/03_MODULES.md M08；握手: 02_PROTOCOLS.md §6
//
// w_req_valid = issue_valid && free_slot_available
// issue_ready = free_slot_available && w_req_ready   (issue_fire = w_req_fire)
// 槽从 w_req fire 保留到对应 mac fire; w_rsp 只写已 occupied 且未
// weight_valid 的匹配槽; head 未返回时不得越序发 mac。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module operand_join (
    input  wire                       clk,
    input  wire                       rst,
    input  wire [`V2_CMD_W-1:0]       context,   // static
    input  wire                       start,     // event
    // ---- 发射输入 -----------------------------------------------------
    input  wire                       issue_valid,
    output wire                       issue_ready,
    input  wire [`V2_ISSUE_W-1:0]     issue_payload,
    // ---- weight 读 ----------------------------------------------------
    output wire                       w_req_valid,
    input  wire                       w_req_ready,
    output wire [`V2_W_REQ_W-1:0]     w_req_payload,
    input  wire                       w_rsp_valid,
    output wire                       w_rsp_ready,
    input  wire [`V2_W_RSP_W-1:0]     w_rsp_payload,
    // ---- mac 输出 ------------------------------------------------------
    output wire                       mac_valid,
    input  wire                       mac_ready,
    output wire [`V2_MAC_W-1:0]       mac_payload,
    // ---- 观测 ----------------------------------------------------------
    output wire                       issue_fire,
    output wire                       join_empty
);
    // ------------------------------------------------------------------
    // TODO(V2): 4 槽环形表
    //  槽数据 = {BG(2P), sign(P), metadata, weight(8C), occupied, weight_valid};
    //  w_req.req_id = 槽号; k_abs = k_base + k_local;
    //  w_rsp 匹配 (job_id, req_id, tile_seq, bg_index) 后写入并置 weight_valid;
    //  mac: head 槽 occupied&&weight_valid 时 valid; fire 后槽释放;
    //  断言: 并发读写同槽 / req_id 重用 / 响应重复 -> $fatal;
    //  join_empty = 4 槽全空且无待发请求。
    assign issue_ready = 1'b0;    // 占位
    assign w_req_valid = 1'b0;    // 占位
    assign w_req_payload = {`V2_W_REQ_W{1'b0}};
    assign w_rsp_ready  = 1'b0;   // 占位
    assign mac_valid    = 1'b0;   // 占位
    assign mac_payload  = {`V2_MAC_W{1'b0}};
    assign issue_fire   = 1'b0;   // 占位
    assign join_empty   = 1'b1;   // 占位

    // synthesis translate_off
    initial $display("TODO: operand_join not implemented (spec M08)");
    // synthesis translate_on

endmodule

`default_nettype wire
