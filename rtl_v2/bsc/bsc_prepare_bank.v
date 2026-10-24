// =====================================================================
// bsc_prepare_bank -- 单个 BSC 准备 bank（实例两份, 双 bank ping-pong）
// Spec: docs/spec_v2/03_MODULES.md M04；状态: 04_STATES_TIMING.md §2
//
// FREE -> FETCH(reserve) -> DETECT(C2) -> COMPACT(C3) -> READY -> ACTIVE
//  C1: 完整 tile 响应锁存 raw_bg/sign + metadata（含 skip_enable）
//  C2: bsc_zero_mask -> normalized BG/sign、keep、rank、EDN（寄存）
//  C3: bsc_addr_compact -> addr_list（寄存, 置 desc_valid）
// ACTIVE 期间 lookup 组合读取; release 事件 -> FREE。
// 准备流水本 bank 内无外部停顿点; EDN=0 也发 desc。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module bsc_prepare_bank (
    input  wire                          clk,
    input  wire                          rst,
    // ---- 预定与装载 ---------------------------------------------------
    input  wire                          reserve,        // event: = act_req fire
    input  wire [`V2_TILE_META_W-1:0]    reserve_meta,
    input  wire                          skip_enable,    // job static
    // ---- tile 数据（act_rsp 数据段, 与响应同拍） -----------------------
    input  wire                          tile_valid,
    output wire                          tile_ready,
    input  wire [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] tile_payload,
    // ---- 描述符输出 ---------------------------------------------------
    output wire                          desc_valid,
    input  wire                          desc_ready,
    output wire [`V2_DESC_W-1:0]         desc_payload,
    // ---- 释放与查询 ---------------------------------------------------
    input  wire                          \release ,      // event; escaped Verilog keyword, port name remains release
    input  wire [3:0]                    lookup_k,
    output wire [2*`V2_P-1:0]            lookup_bg,      // 取反后, mask 后
    output wire [`V2_P-1:0]              lookup_sign,
    output wire                          free
);
    localparam S_FREE=3'd0, S_FETCH=3'd1, S_DETECT=3'd2,
               S_COMPACT=3'd3, S_READY=3'd4, S_ACTIVE=3'd5;
    reg [2:0] state_q;

    // ---- 保存寄存器: tile_meta / normalized BG / sign / keep / rank / edn / addr_list
    // ------------------------------------------------------------------
    // TODO(V2):
    //  - 状态机按 04 §2; C1 锁存 -> C2 例化 bsc_zero_mask 寄存输出 ->
    //    C3 例化 bsc_addr_compact 寄存 addr_list;
    //  - lookup: addr_list 中 cursor 由外部(sparse_issue)持有, 本模块仅
    //    按 lookup_k 组合读 normalized_bg/sign; 仅 ACTIVE 且 k 属于当前
    //    地址表时有效;
    //  - desc_payload = {tile_meta, keep, edn, addr_list};
    //  - release 仅在 ACTIVE 接受; free = (state==S_FREE)。
    assign tile_ready  = (state_q == S_FETCH);  // 简化占位
    assign desc_valid  = 1'b0;                  // 占位
    assign desc_payload = {`V2_DESC_W{1'b0}};
    assign lookup_bg   = {2*`V2_P{1'b0}};
    assign lookup_sign = {`V2_P{1'b0}};
    assign free        = (state_q == S_FREE);

    always @(posedge clk) begin
        if (rst) state_q <= S_FREE;
        else     state_q <= state_q; // TODO: 按 04 §2 转移
    end

    // synthesis translate_off
    initial $display("TODO: bsc_prepare_bank not implemented (spec M04)");
    // synthesis translate_on

endmodule

`default_nettype wire
