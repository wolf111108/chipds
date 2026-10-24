// =====================================================================
// bsc_accel_v2 -- v2 顶层：只实例化/连接下列模块，不内嵌全局调度 FSM
// Spec: docs/spec_v2/03_MODULES.md M00；数据流: 01_ARCHITECTURE.md §1
//
// job_controller / operand_store / bsc_frontend(含 2x prepare_bank)
// sparse_issue / operand_join / dsp_mac_array / result_reader / pot_quantizer
// 数组通道/子模块之间不允许跨 clk。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module bsc_accel_v2 (
    input  wire                       clk,
    input  wire                       rst,            // 同步高有效
    // ---- 装载 ----------------------------------------------------------
    input  wire                       load_valid,
    output wire                       load_ready,
    input  wire [`V2_LOAD_W_TOTAL-1:0] load_payload,
    output wire                       load_rsp_valid,
    input  wire                       load_rsp_ready,
    output wire [`V2_LOAD_RSP_W-1:0]  load_rsp_payload,
    // ---- 命令 ----------------------------------------------------------
    input  wire                       cmd_valid,
    output wire                       cmd_ready,
    input  wire [`V2_CMD_W-1:0]       cmd_payload,
    // ---- 结果与状态 -----------------------------------------------------
    output wire                       out_valid,
    input  wire                       out_ready,
    output wire [`V2_OUT_W-1:0]       out_payload,
    output wire                       status_valid,
    input  wire                       status_ready,
    output wire [`V2_STATUS_W-1:0]    status_payload,
    // ---- 占用指示 -------------------------------------------------------
    output wire                       busy
);
    // ---------------- 内部连线（按 01 §1 架构图） -----------------------
    // controller <-> store
    wire       load_enable, load_idle;
    wire [`V2_CMD_W-1:0] context;
    wire       start, run_enable, mac_enable, emit_enable;
    // store <-> frontend (act)
    wire       act_req_valid, act_req_ready, act_rsp_valid, act_rsp_ready;
    wire [`V2_TILE_META_W-1:0]              act_req_payload;
    wire [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] act_rsp_payload;
    // frontend <-> issue
    wire       desc_valid, desc_ready;
    wire [`V2_DESC_W-1:0] desc_payload;
    wire       rel_v; wire [16:0] rel_p;
    wire       lookup_bank_o, lookup_bank_i;
    wire [3:0] lookup_k_o, lookup_k_i;
    wire [2*`V2_P-1:0] lookup_bg; wire [`V2_P-1:0] lookup_sign;
    // issue <-> join
    wire       issue_valid, issue_ready, issue_fire_ev;
    wire [`V2_ISSUE_W-1:0] issue_payload;
    // join <-> store (weight)
    wire       w_req_valid, w_req_ready, w_rsp_valid, w_rsp_ready;
    wire [`V2_W_REQ_W-1:0] w_req_payload;
    wire [`V2_W_RSP_W-1:0] w_rsp_payload;
    // join <-> array
    wire       mac_valid, mac_ready;
    wire [`V2_MAC_W-1:0] mac_payload;
    wire       join_empty, pipe_empty, frontend_idle, reader_empty;
    wire       mac_retire_v; wire [44:0] mac_retire_p;
    wire [26:0] tile_issued_p;
    // array/reader/quantizer
    wire [`V2_P*`V2_C*32-1:0] sum_tile;
    wire [64*`V2_C-1:0] qtable;
    wire       qin_valid, qin_ready;
    wire [`V2_QIN_W-1:0] qin_payload;
    wire       out_last_w = out_valid && out_ready && out_payload[81];

    // ------------------------------------------------------------------
    // TODO(V4): 按模块端口表逐一下例化并连线（信号已按 02 §5 通道字典声明）。
    //  job_controller / operand_store / bsc_frontend / sparse_issue /
    //  operand_join / dsp_mac_array / result_reader / pot_quantizer
    //  注意: qtable 由 store 驱动, controller 与 reader 共享只读。

    assign busy = 1'b0;               // 占位: = controller.busy
    assign load_ready = 1'b0;         // 占位
    assign load_rsp_valid = 1'b0;     // 占位
    assign load_rsp_payload = {`V2_LOAD_RSP_W{1'b0}};
    assign cmd_ready = 1'b0;          // 占位
    assign out_valid = 1'b0;          // 占位
    assign out_payload = {`V2_OUT_W{1'b0}};
    assign status_valid = 1'b0;       // 占位
    assign status_payload = {`V2_STATUS_W{1'b0}};

    // synthesis translate_off
    initial $display("TODO: bsc_accel_v2 not implemented (spec M00)");
    // synthesis translate_on

endmodule

`default_nettype wire
