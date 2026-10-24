// =====================================================================
// operand_store -- 操作数/参数图像存储与读写适配
// Spec: docs/spec_v2/03_MODULES.md M02；布局: 02_PROTOCOLS.md §2.1
//
// region 0 ACT_BG   tile 内 bit = 2*(t*T+k); tile 字节起点 =
//                  (g*SEG_MAX+seg)*(P*T*2/8)
// region 1 ACT_SIGN tile 内 bit = t*T+k; tile 字节起点 = seg*(P*T/8)
// region 2 WEIGHT   byte = k_abs*C + c（W4 用低 4bit）
// region 3 QPARAM   byte = 8*c; [31:0]=bias, [38:32]=exp, [63:39]=0
//
// baseline 读延迟 2 拍, 但端口是弹性请求/响应; 必须为不可停的 RAM
// 响应预留槽（act 2 / weight 4）; 读端口独立仲裁, 不允许 ACT 背压
// 破坏 WEIGHT 数据。RAM 内容不用 rst 清零, 只清请求/响应控制。
// 实现可分为 act_store / weight_store / quant_param_store + 两个响应 FIFO。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module operand_store (
    input  wire                      clk,
    input  wire                      rst,
    // ---- 装载 --------------------------------------------------------
    input  wire                      load_valid,
    output wire                      load_ready,     // 仅 load_enable 时为 1
    input  wire [`V2_LOAD_W_TOTAL-1:0] load_payload, // region/addr/data/strb
    output wire                      load_rsp_valid,
    input  wire                      load_rsp_ready,
    output reg  [`V2_LOAD_RSP_W-1:0] load_rsp_payload,
    input  wire                      load_enable,
    output wire                      load_idle,
    // ---- ACT tile 读写 -----------------------------------------------
    input  wire                      act_req_valid,
    output wire                      act_req_ready,
    input  wire [`V2_TILE_META_W-1:0] act_req_payload,
    output wire                      act_rsp_valid,
    input  wire                      act_rsp_ready,
    output reg  [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] act_rsp_payload,
    // ---- weight 行读写 -----------------------------------------------
    input  wire                      w_req_valid,
    output wire                      w_req_ready,
    input  wire [`V2_W_REQ_W-1:0]    w_req_payload,
    output wire                      w_rsp_valid,
    input  wire                      w_rsp_ready,
    output reg  [`V2_W_RSP_W-1:0]    w_rsp_payload,
    // ---- 参数表（static） ---------------------------------------------
    output wire [64*`V2_C-1:0]       qtable
);
    // ------------------------------------------------------------------
    // TODO(V2): 四个 region 的行为 RAM + 地址公式展开 + 响应 FIFO/tag 流水
    //  - load: strb 逐字节写; 越界 code=1 且不改变存储; 每 fire 恰一次响应;
    //  - act_rsp = {tile_meta, raw_bg(2PT), sign(PT)}; tag 随读流水保存,
    //    不从当前地址总线反推;
    //  - w_rsp = {同 w_req 字段, weight(8C)}; 一整行 C 个 8bit 槽一次交付;
    //    物理多拍读取必须收齐再发布;
    //  - response_reserved = accepted - delivered; 发读命令前预留响应槽。
    assign load_ready = 1'b0;      // 占位
    assign load_idle  = 1'b1;
    assign act_req_ready = 1'b0;   // 占位
    assign act_rsp_valid = 1'b0;   // 占位
    assign w_req_ready  = 1'b0;    // 占位
    assign w_rsp_valid  = 1'b0;    // 占位
    assign qtable = {64*`V2_C{1'b0}}; // 占位

    // synthesis translate_off
    initial $display("TODO: operand_store not implemented (spec M02)");
    // synthesis translate_on

endmodule

`default_nettype wire
