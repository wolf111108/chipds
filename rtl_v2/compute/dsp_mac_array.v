// =====================================================================
// dsp_mac_array -- P/2 x C/2 个 bg_dsp_mac_2x2 组成的 2x2 分组阵列
// Spec: docs/spec_v2/03_MODULES.md M09；流水: 04_STATES_TIMING.md §4
//
// 每组 (tp,cp) 映射 t=2*tp, c=2*cp, 四路 acc 回填 (t,c)(t,c+1)(t+1,c)(t+1,c+1)。
// 核心连线（对既有已验证模块, 不修改）:
//   ce=1; clear=start; in_valid=mac_fire; in_shift=2*bg_index;
//   last_bg=(bg_index==0); weight_int4=(weight_bits==4); in_last=0;
// mac_retire: 3 级影子 valid 流水, E4 沿前的 valid[2] 驱动（不是核心
// 的 registered commit_valid）; 全部核心共享 valid/ce, 同步退休。
// sum_tile: token-major, bit offset=(t*C+c)*32, EMIT 期间冻结。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module dsp_mac_array (
    input  wire                        clk,
    input  wire                        rst,
    input  wire [`V2_CMD_W-1:0]        context,     // static
    input  wire                        start,       // event: 清 acc/影子
    input  wire                        mac_enable,  // level: RUN/DRAIN
    // ---- mac 输入 ------------------------------------------------------
    input  wire                        mac_valid,
    output wire                        mac_ready,
    input  wire [`V2_MAC_W-1:0]        mac_payload,
    // ---- 退休事件 ------------------------------------------------------
    output reg                         mac_retire_valid,
    output reg  [44:0]                 mac_retire_payload, // job16,seq16,g3,k10
    output wire                        pipe_empty,
    // ---- 累加结果（static, EMIT 只读） ----------------------------------
    output wire [`V2_P*`V2_C*32-1:0]   sum_tile
);
    // ---- mac 包字段切分（02 §5, LSB-first） ----------------------------
    // [15:0] job_id | [31:16] tile_seq | [34:32] bg_index
    // [44:35] k_abs | [44+2P:45] bg | [+P] sign | [高位 8C] weight
    wire [15:0]       m_job  = mac_payload[15:0];
    wire [15:0]       m_seq  = mac_payload[31:16];
    wire [2:0]        m_g    = mac_payload[34:32];
    wire [9:0]        m_k    = mac_payload[44:35];
    wire [2*`V2_P-1:0] m_bg  = mac_payload[44+2*`V2_P-1:45];
    wire [`V2_P-1:0]  m_sign = mac_payload[44+3*`V2_P-1:45+2*`V2_P];
    wire [8*`V2_C-1:0] m_w   = mac_payload[`V2_MAC_W-1:45+3*`V2_P];

    wire [3:0] weight_bits = context[118:115];
    wire       w_int4 = (weight_bits == 4'd4);

    assign mac_ready = mac_enable;   // RUN/DRAIN 接收, 其余 0
    wire mac_fire = mac_valid && mac_ready;

    // ------------------------------------------------------------------
    // TODO(V3):
    //  1) 影子 valid/tag 流水(3 级, 与 DSP 的 A/B、M、P 对齐):
    //     E1 接受, E3 沿后产物有效, E4 沿更新 acc; E4 沿前 valid[2]
    //     驱动 mac_retire; start 清全部影子 valid;
    //  2) generate P/2*C/2 个 bg_dsp_mac_2x2:
    //     每个 (tp,cp): bg0=m_bg[4*tp+:2]? -- 注意 token lane 映射 t=2*tp,
    //     bg0=token t 的 2bit, bg1=token t+1 的 2bit;
    //     weight0=m_w[8*(2*cp)+:8], weight1=m_w[8*(2*cp+1)+:8];
    //     sign0=m_sign[2*tp], sign1=m_sign[2*tp+1];
    //     连线见文件头; acc 回填四路到 sum_tile 对应 (t,c) 位置;
    //  3) pipe_empty = 影子 valid 全 0。
    assign pipe_empty = 1'b1;   // 占位
    assign sum_tile = {`V2_P*`V2_C*32{1'b0}}; // 占位: 由核心 acc 输出拼接

    // synthesis translate_off
    initial $display("TODO: dsp_mac_array not implemented (spec M09)");
    // synthesis translate_on

endmodule

`default_nettype wire
