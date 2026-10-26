// =====================================================================
// sparse_issue -- 按地址表逐项发射有效 K
// Spec: docs/spec_v2/03_MODULES.md M07；状态: 04_STATES_TIMING.md §3
//
// WAIT_DESC --desc fire--> (edn>0 ? ISSUE : CLOSE)
// ISSUE: 每次 issue fire 推进 cursor; 最后一次 -> CLOSE
// CLOSE: 发 release + tile_issued, 回 WAIT_DESC（空/非空都恰一次）
// lookup 输出指向当前 head 地址; 当前 bank 在 issue 受阻时不改变。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module sparse_issue (
    input  wire                        clk,
    input  wire                        rst,
    input  wire                        start,        // event
    input  wire                        run_enable,   // level
    // ---- 描述符输入 ---------------------------------------------------
    input  wire                        desc_valid,
    output wire                        desc_ready,
    input  wire [`V2_DESC_W-1:0]       desc_payload,
    // ---- bank lookup --------------------------------------------------
    output wire                        lookup_bank,
    output wire [3:0]                  lookup_k,
    input  wire [2*`V2_P-1:0]          lookup_bg,
    input  wire [`V2_P-1:0]            lookup_sign,
    // ---- 发射 ----------------------------------------------------------
    output wire                        issue_valid,
    input  wire                        issue_ready,
    output wire [`V2_ISSUE_W-1:0]      issue_payload,
    // ---- 事件输出 ------------------------------------------------------
    output reg                         release_valid,
    output reg  [16:0]                 release_payload,  // bank_id+tile_seq
    output reg                         tile_issued_valid,
    output reg  [26:0]                 tile_issued_payload // seq,edn,kvc,final
);
    localparam S_WAIT_DESC=2'd0, S_ISSUE=2'd1, S_CLOSE=2'd2;
    localparam TMW = `V2_TILE_META_W;

    reg [1:0] state_q, state_d;

    // desc payload 字段（LSB-first: meta, keep16, edn5, addr_list64）
    wire [15:0] keep_in = desc_payload[TMW +: 16];
    wire [4:0]  edn_in  = desc_payload[TMW+16 +: 5];

    // ---- 锁存的当前 tile 描述符 ----------------------------------------
    reg [TMW-1:0]     meta_q;
    reg [63:0]        addr_q;
    reg [4:0]         edn_q;
    reg [3:0]         cursor_q, cursor_d;   // 已 fire 的有效项计数

    wire desc_fire  = desc_valid  && desc_ready;
    wire issue_fire = issue_valid && issue_ready;

    // WAIT_DESC 的 desc fire 将 cursor 清零; edn=0 直接 CLOSE, issue_valid 恒 0
    assign desc_ready = run_enable && (state_q == S_WAIT_DESC);

    // 当前 head 的 k_local 来自地址表; lookup 输出在受阻期间自然稳定
    wire [3:0] head_k = addr_q[4*cursor_q +: 4];
    assign lookup_bank = meta_q[32];
    assign lookup_k    = head_k;

    assign issue_valid = run_enable && (state_q == S_ISSUE);
    assign issue_payload = {lookup_sign, lookup_bg, cursor_q, meta_q};

    // ---- 状态转移 ---------------------------------------------------------
    always @(*) begin
        state_d  = state_q;
        cursor_d = cursor_q;
        case (state_q)
            S_WAIT_DESC:
                if (desc_fire)
                    if (edn_in == 5'd0) state_d = S_CLOSE;
                    else begin state_d = S_ISSUE; cursor_d = 4'd0; end
            S_ISSUE:
                // 每次 issue fire 推进; 最后一次 fire -> CLOSE
                if (issue_fire) begin
                    if (cursor_q == edn_q - 5'd1) state_d = S_CLOSE;
                    else                          cursor_d = cursor_q + 4'd1;
                end
            S_CLOSE:
                state_d = S_WAIT_DESC;   // 事件一拍发出后回 WAIT
            default: state_d = S_WAIT_DESC;
        endcase
        if (rst) begin state_d = S_WAIT_DESC; cursor_d = 4'd0; end
    end

    // ---- CLOSE 事件（恰一拍） ---------------------------------------------
    // k_valid_count = k_mask 的 popcount（段内有效 K 位置数, 与稀疏无关）
    reg [4:0] kvc;
    integer ki;
    always @(*) begin
        kvc = 5'd0;
        for (ki = 0; ki < 16; ki = ki + 1)
            kvc = kvc + {4'b0, meta_q[52+`V2_P+ki]};
    end
    always @(*) begin
        release_valid      = (state_q == S_CLOSE);
        release_payload    = {meta_q[31:16], meta_q[32]};   // tile_seq16, bank_id1
        tile_issued_valid  = (state_q == S_CLOSE);
        // {final1, k_valid_count5, edn5, tile_seq16} = 27bit
        tile_issued_payload = {meta_q[TMW-1], kvc, edn_q, meta_q[31:16]};
    end

    // ---- 寄存器 ------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state_q <= S_WAIT_DESC; cursor_q <= 4'd0;
            meta_q <= '0; addr_q <= '0; edn_q <= 5'd0;
        end else begin
            state_q  <= state_d;
            cursor_q <= cursor_d;
            if (desc_fire) begin
                meta_q <= desc_payload[TMW-1:0];
                edn_q  <= edn_in;
                addr_q <= desc_payload[TMW+21 +: 64];
            end
        end
    end

endmodule

`default_nettype wire
