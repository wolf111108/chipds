// =====================================================================
// bsc_frontend -- 双 bank 调度、ACT 读仲裁与有序描述符输出
// Spec: docs/spec_v2/03_MODULES.md M03
//
// 产生 (g, seg, tile_seq): g 从 G-1 到 0, seg 从 0 到 S-1,
// tile_seq=(G-1-g)*S+seg 递增; desc 严格按 tile_seq 输出（EDN=0 也发）。
// 候选请求先入候选寄存器再置 act_req_valid; 同沿补位必须用更新后的
// free 集合（排除本沿刚 reserve 的 bank）; 简单实现可下一拍再补。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module bsc_frontend (
    input  wire                        clk,
    input  wire                        rst,
    input  wire [`V2_CMD_W-1:0]        context,      // static
    input  wire                        start,        // event
    input  wire                        run_enable,   // level
    // ---- ACT 读写 ----------------------------------------------------
    output wire                        act_req_valid,
    input  wire                        act_req_ready,
    output wire [`V2_TILE_META_W-1:0]  act_req_payload,
    input  wire                        act_rsp_valid,
    output wire                        act_rsp_ready,
    input  wire [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] act_rsp_payload,
    // ---- 描述符 -------------------------------------------------------
    output wire                        desc_valid,
    input  wire                        desc_ready,
    output wire [`V2_DESC_W-1:0]       desc_payload,
    // ---- bank 释放与 lookup 转发 ---------------------------------------
    input  wire                        release_valid,
    input  wire [16:0]                 release_payload, // bank_id1+tile_seq16
    output wire                        lookup_bank,
    input  wire [3:0]                  lookup_k,
    output wire [2*`V2_P-1:0]          lookup_bg,
    output wire [`V2_P-1:0]            lookup_sign,
    output wire                        frontend_idle
);
    // ------------------------------------------------------------------
    // TODO(V2):
    //  - 计划游标 (g,seg) 依 00 §4 顺序推进; 生成 tile_meta
    //    (k_base=16*seg, final_tile=(g==0 && seg==S-1), token/k_mask 派生自 context);
    //  - 两个 bsc_prepare_bank 实例; reserve=act_req_fire&bank 选中;
    //  - act_rsp 按 bank_id 路由并校验 tile_seq;
    //  - desc: 选择下一个预期 seq, 先完成的后续 bank 等待;
    //  - frontend_idle = 计划结束 && 无候选请求 && 两 bank 均 FREE。
    assign act_req_valid = 1'b0;    // 占位
    assign act_req_payload = {`V2_TILE_META_W{1'b0}};
    assign act_rsp_ready = 1'b0;    // 占位
    assign desc_valid = 1'b0;       // 占位
    assign desc_payload = {`V2_DESC_W{1'b0}};
    assign lookup_bank = 1'b0;
    assign lookup_bg = {2*`V2_P{1'b0}};
    assign lookup_sign = {`V2_P{1'b0}};
    assign frontend_idle = 1'b1;    // 占位

    // synthesis translate_off
    initial $display("TODO: bsc_frontend not implemented (spec M03)");
    // synthesis translate_on

endmodule

`default_nettype wire
