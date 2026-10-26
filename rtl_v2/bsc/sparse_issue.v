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
`include "config_v2.vh"

module sparse_issue (
    input  wire                            clk,
    input  wire                            rst,
    input  wire                            start,        // event
    input  wire                            run_enable,   // level
    // ---- 描述符输入 ---------------------------------------------------
    input  wire                            desc_valid,
    output wire                            desc_ready,
    input  wire [`V2_DESC_W-1:0]           desc_payload,
    // ---- bank lookup --------------------------------------------------
    output wire                            lookup_bank,
    output wire [3:0]                      lookup_k,
    input  wire [2*`V2_P-1:0]              lookup_bg,
    input  wire [`V2_P-1:0]                lookup_sign,
    // ---- 发射 ----------------------------------------------------------
    output wire                            issue_valid,
    input  wire                            issue_ready,
    output wire [`V2_ISSUE_W-1:0]          issue_payload,
    // ---- 事件输出 ------------------------------------------------------
    output reg                             release_valid,
    output reg  [16:0]                     release_payload,  // bank_id+tile_seq
    output reg                             tile_issued_valid,
    output reg  [26:0]                     tile_issued_payload // seq,edn,k_valid_count,final
);
    localparam [1:0] S_WAIT_DESC = 2'd0,
                     S_ISSUE     = 2'd1,
                     S_CLOSE     = 2'd2;
    localparam integer META_W = `V2_TILE_META_W;

    reg [1:0] state_q, state_d;

    // desc payload 字段（LSB-first: meta, keep16, edn5, addr_list64）
    wire [4:0]  desc_edn  = desc_payload[META_W+16 +: 5];

    // ---- 锁存的当前 tile 描述符 ----------------------------------------
    reg [META_W-1:0] tile_meta_q;
    reg [63:0]       addr_list_q;
    reg [4:0]        edn_q;
    reg [3:0]        cursor_q, cursor_d; // compressed-list ordinal, 0..15

    wire desc_fire  = desc_valid  && desc_ready;
    wire issue_fire = issue_valid && issue_ready;

    // WAIT_DESC 的 desc fire 将 cursor 清零; edn=0 直接 CLOSE, issue_valid 恒 0
    assign desc_ready = !rst && !start && run_enable && (state_q == S_WAIT_DESC);

    // 当前 head 的 k_local 来自地址表; lookup 输出在受阻期间自然稳定
    wire [3:0] head_k = addr_list_q[4*cursor_q +: 4];
    wire [15:0] current_k_mask = tile_meta_q[52+`V2_P +: 16];
    assign lookup_bank = tile_meta_q[32];
    assign lookup_k    = head_k;

    assign issue_valid = !rst && !start && run_enable && (state_q == S_ISSUE);
    // cursor is an ordinal in the compressed list; head_k is the actual K.
    // The BG lookup and weight request must identify the same physical K.
    assign issue_payload = {lookup_sign, lookup_bg, head_k, tile_meta_q};

    // ---- 状态转移 ---------------------------------------------------------
    always @(*) begin
        state_d  = state_q;
        cursor_d = cursor_q;
        case (state_q)
            S_WAIT_DESC: begin
                if (desc_fire) begin
                    cursor_d = 4'd0;
                    state_d = (desc_edn == 5'd0) ? S_CLOSE : S_ISSUE;
                end
            end
            S_ISSUE: begin
                // 每次 issue fire 推进; 最后一次 fire -> CLOSE
                if (issue_fire) begin
                    if ({1'b0, cursor_q} + 5'd1 == edn_q)
                        state_d = S_CLOSE;
                    else
                        cursor_d = cursor_q + 4'd1;
                end
            end
            S_CLOSE:
                state_d = S_WAIT_DESC;   // 事件一拍发出后回 WAIT
            default: state_d = S_WAIT_DESC;
        endcase
    end

    // ---- CLOSE 事件（恰一拍） ---------------------------------------------
    // k_valid_count = k_mask 的 popcount（段内有效 K 位置数, 与稀疏无关）
    reg [4:0] k_valid_count;
    integer ki;
    always @(*) begin
        k_valid_count = 5'd0;
        for (ki = 0; ki < 16; ki = ki + 1)
            k_valid_count = k_valid_count + {4'b0, current_k_mask[ki]};
    end
    always @(*) begin
        release_valid      = !rst && !start && (state_q == S_CLOSE);
        release_payload    = {tile_meta_q[31:16], tile_meta_q[32]};   // tile_seq16, bank_id1
        tile_issued_valid  = !rst && !start && (state_q == S_CLOSE);
        // {final1, k_valid_count5, edn5, tile_seq16} = 27bit
        tile_issued_payload = {tile_meta_q[META_W-1], k_valid_count, edn_q, tile_meta_q[31:16]};
    end

    // ---- 寄存器 ------------------------------------------------------------
    always @(posedge clk) begin
        if (rst || start) begin
            state_q     <= S_WAIT_DESC;
            cursor_q    <= 4'd0;
            tile_meta_q <= {META_W{1'b0}};
            addr_list_q <= 64'd0;
            edn_q       <= 5'd0;
        end else begin
            state_q  <= state_d;
            cursor_q <= cursor_d;
            if (desc_fire) begin
                tile_meta_q <= desc_payload[0 +: META_W];
                edn_q       <= desc_edn;
                addr_list_q <= desc_payload[META_W+21 +: 64];
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!rst && !start) begin
            if (desc_fire && (desc_edn > 5'd16))
                $fatal(1, "sparse_issue: EDN exceeds segment capacity");
            if (issue_valid && ({1'b0, cursor_q} >= edn_q))
                $fatal(1, "sparse_issue: cursor is outside descriptor EDN");
            if (issue_fire && !current_k_mask[head_k])
                $fatal(1, "sparse_issue: attempted to issue a padding K position");
            if (tile_issued_valid && (edn_q > k_valid_count))
                $fatal(1, "sparse_issue: EDN exceeds valid K count");
        end
    end
`endif

endmodule

`default_nettype wire
