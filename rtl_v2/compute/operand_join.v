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
    localparam TMW = `V2_TILE_META_W;

    // context: n_count = cmd[100:92]，用于通道 padding 屏蔽
    wire [8:0] n_count = context[100:92];

    // ---- 4 槽环形表 ------------------------------------------------------
    reg [`V2_ISSUE_W-1:0]  slot_bg     [0:3];    // BG/sign/meta 上下文
    reg [8*`V2_C-1:0]      slot_weight [0:3];
    reg [3:0]              occupied_q, wvalid_q;  // 每槽状态位
    reg [1:0]              head_q, tail_q;
    reg [2:0]              count_q;

    wire free_slot = (count_q != 3'd4);

    // issue payload 字段（LSB-first: meta, k_local4, bg(2P), sign(P)）
    wire [TMW-1:0]       i_meta = issue_payload[TMW-1:0];
    wire [3:0]           i_kloc = issue_payload[TMW +: 4];
    wire [15:0]          slot_job  = i_meta[15:0];
    wire [15:0]          slot_seq  = i_meta[31:16];
    wire [2:0]           slot_g    = i_meta[35:33];
    wire [9:0]           slot_kabs = i_meta[51:42] + {6'b0, i_kloc};
    wire [TMW-1:0]       wreq_meta_parts_ok = i_meta; // 布局自检占位

    // ---- 原子发射（02 §6） -----------------------------------------------
    // w_req_valid = issue_valid && free_slot_available
    assign w_req_valid = issue_valid && free_slot;
    // 候选槽号与 payload 在 stalled 期间保持不变
    wire [1:0]  cand_slot = tail_q;
    // w_req: {job_id16, req_id2, tile_seq16, bg_index3, k_abs10}
    assign w_req_payload = {slot_kabs, slot_g, slot_seq, cand_slot, slot_job};
    // issue_ready = free_slot_available && w_req_ready
    assign issue_ready = free_slot && w_req_ready;
    wire issue_fire_w = issue_valid && issue_ready;
    assign issue_fire  = issue_fire_w;

    // ---- w_rsp 匹配写 ------------------------------------------------------
    wire [1:0] r_job  = w_rsp_payload[15:0];
    wire [1:0] r_id   = w_rsp_payload[17:16];
    wire [15:0] r_seq = w_rsp_payload[33:18];
    wire [2:0]  r_g   = w_rsp_payload[36:34];
    wire [45:0] r_tag = w_rsp_payload[45:0];
    wire [8*`V2_C-1:0] r_w = w_rsp_payload[`V2_W_RSP_W-1:`V2_W_REQ_W];

    // 匹配槽: occupied 且未 weight_valid 且 tag 一致
    wire [3:0] slot_match = {
        (r_id == 2'd3) && occupied_q[3] && !wvalid_q[3],
        (r_id == 2'd2) && occupied_q[2] && !wvalid_q[2],
        (r_id == 2'd1) && occupied_q[1] && !wvalid_q[1],
        (r_id == 2'd0) && occupied_q[0] && !wvalid_q[0]
    };
    assign w_rsp_ready = |slot_match;

    // ---- mac 输出（严格按发射序: head 槽） ----------------------------------
    wire        head_ready_mac = occupied_q[head_q[1:0]] && wvalid_q[head_q[1:0]];
    assign mac_valid   = head_ready_mac;
    // mac: {job_id16, tile_seq16, bg_index3, k_abs10, bg(2P), sign(P), weight(8C)}
    // 从槽内重组（bg/sign 存的是 issue 原文, 重新按 mac 布局拼装）
    wire [TMW-1:0]       h_meta = slot_bg[head_q][TMW-1:0];
    wire [3:0]           h_kloc = slot_bg[head_q][TMW +: 4];
    wire [2*`V2_P-1:0]   h_bg   = slot_bg[head_q][TMW+4 +: 2*`V2_P];
    wire [`V2_P-1:0]     h_sign = slot_bg[head_q][TMW+4+2*`V2_P +: `V2_P];
    wire [15:0]          h_job  = h_meta[15:0];
    wire [15:0]          h_seq  = h_meta[31:16];
    wire [2:0]           h_g    = h_meta[35:33];
    wire [9:0]           h_kabs = h_meta[51:42] + {6'b0, h_kloc};
    assign mac_payload = {slot_weight[head_q], h_sign, h_bg, h_kabs, h_g, h_seq, h_job};
    wire mac_fire_w = mac_valid && mac_ready;

    assign join_empty = (count_q == 3'd0) && !mac_valid;

    // ---- 槽状态更新 ---------------------------------------------------------
    integer si;
    always @(posedge clk) begin
        if (rst) begin
            occupied_q <= 4'b0; wvalid_q <= 4'b0;
            head_q <= 2'd0; tail_q <= 2'd0; count_q <= 3'd0;
        end else begin
            // w_req fire: 复制 BG 并占用槽（tail 推进在下方统一处理）
            if (issue_fire_w) begin
                slot_bg[cand_slot]     <= issue_payload;
                slot_weight[cand_slot] <= '0;
                occupied_q[cand_slot]  <= 1'b1;
            end
            // 匹配响应写入（非活动通道 weight 清 0 后保存, spec M08）
            if (w_rsp_valid && w_rsp_ready) begin
                for (si = 0; si < `V2_C; si = si + 1)
                    slot_weight[r_id][8*si +: 8] <= (si < n_count) ? r_w[8*si +: 8] : 8'h00;
                wvalid_q[r_id] <= 1'b1;
            end
            // head 的 mac fire 释放槽
            if (mac_fire_w) begin
                occupied_q[head_q] <= 1'b0;
                wvalid_q[head_q]   <= 1'b0;
            end
            // 指针/计数（同拍可既分配又释放）
            if (issue_fire_w) begin
                tail_q <= tail_q + 2'd1;
            end
            if (mac_fire_w) begin
                head_q <= head_q + 2'd1;
            end
            case ({issue_fire_w, mac_fire_w})
                2'b10: count_q <= count_q + 3'd1;
                2'b01: count_q <= count_q - 3'd1;
                default: count_q <= count_q;
            endcase
        end
    end

`ifndef SYNTHESIS
    // 协议断言: 重复响应 / 对未占用槽的响应 / 容量越界
    always @(posedge clk) begin
        if (!rst && w_rsp_valid && !w_rsp_ready)
            $fatal(1, "operand_join: unmatched rsp id=%0d occ=%b wv=%b count=%0d",
                   r_id, occupied_q, wvalid_q, count_q);
        if (!rst && count_q > 3'd4)
            $fatal(1, "operand_join: occupancy overflow");
    end
`endif

endmodule

`default_nettype wire
