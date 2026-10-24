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
    reg [1:0] state_q;

    // ------------------------------------------------------------------
    // TODO(V2):
    //  - WAIT_DESC: desc fire 锁存 meta/addr_list/edn, cursor=0;
    //    edn==0 直接 CLOSE, issue_valid 恒 0;
    //  - ISSUE: lookup_k = addr_list[4*cursor+:4]; issue_payload =
    //    {tile_meta, k_local, lookup_bg, lookup_sign}; fire 后 cursor++;
    //    cursor==edn-1 的 fire -> CLOSE;
    //  - CLOSE: 发 release(bank_id,tile_seq) + tile_issued(seq,edn,kvc,final)
    //    后回 WAIT_DESC; 事件各恰一次。
    assign desc_ready  = (state_q == S_WAIT_DESC) && run_enable;
    assign lookup_bank = 1'b0;    // 占位: 锁存 desc 的 bank_id
    assign lookup_k    = 4'd0;    // 占位
    assign issue_valid = 1'b0;    // 占位
    assign issue_payload = {`V2_ISSUE_W{1'b0}};

    always @(posedge clk) begin
        if (rst) state_q <= S_WAIT_DESC;
        else     state_q <= state_q; // TODO: 按 04 §3 转移
    end

    // synthesis translate_off
    initial $display("TODO: sparse_issue not implemented (spec M07)");
    // synthesis translate_on

endmodule

`default_nettype wire
