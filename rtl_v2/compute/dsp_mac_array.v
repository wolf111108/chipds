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
    // ---- mac 包字段切分（02 §5, LSB-first; indexed part-select 修 G05） ----
    wire [15:0]        m_job  = mac_payload[15:0];
    wire [15:0]        m_seq  = mac_payload[31:16];
    wire [2:0]         m_g    = mac_payload[34:32];
    wire [9:0]         m_k    = mac_payload[44:35];
    wire [2*`V2_P-1:0] m_bg   = mac_payload[45 +: 2*`V2_P];
    wire [`V2_P-1:0]   m_sign = mac_payload[45+2*`V2_P +: `V2_P];
    wire [8*`V2_C-1:0] m_w    = mac_payload[45+3*`V2_P +: 8*`V2_C];

    wire [3:0] weight_bits = context[118:115];
    wire       w_int4 = (weight_bits == 4'd4);
    // token/channel 有效数（context: m_count=[91:88], n_count=[100:92]）
    wire [3:0] m_count = context[91:88];
    wire [8:0] n_count = context[100:92];

    assign mac_ready = mac_enable;   // RUN/DRAIN 接收, 其余 0
    wire mac_fire = mac_valid && mac_ready;

    // ---- 3 级影子 valid/tag 流水（与 DSP A/B、M、P 对齐） -----------------
    // E1 接受 -> v[0]; 一拍后 v[1]; 再一拍 v[2]; E4 沿更新 acc 并驱动 retire
    reg [2:0] shadow_v;
    reg [44:0] shadow_tag [0:2];
    always @(posedge clk) begin
        if (rst || start) begin
            shadow_v <= 3'b000;
        end else begin
            shadow_v <= {shadow_v[1:0], mac_fire};
            if (mac_fire)
                shadow_tag[0] <= {m_k, m_g, m_seq, m_job};
            shadow_tag[1] <= shadow_tag[0];
            shadow_tag[2] <= shadow_tag[1];
        end
    end

    // mac_retire: E4 沿前(即 v[2] 有效时)给出, 携带 E1 项的 tag
    assign mac_retire_valid   = shadow_v[2];
    assign mac_retire_payload = shadow_tag[2];

    assign pipe_empty = (shadow_v == 3'b000);

    // ---- P/2 x C/2 个 bg_dsp_mac_2x2 分组 -----------------------------------
    // 每个 (tp,cp): t0=2*tp, t1=2*tp+1, c0=2*cp, c1=2*cp+1
    // 连线: ce=1; clear=start; in_valid=mac_fire; in_shift=2*bg_index;
    //       last_bg=(bg_index==0); weight_int4; in_last=0（02 §8）
    wire [`V2_P*`V2_C*32-1:0] acc_bus;

    genvar tp, cp;
    generate
        for (tp = 0; tp < `V2_P/2; tp = tp + 1) begin : g_tp
            for (cp = 0; cp < `V2_C/2; cp = cp + 1) begin : g_cp
                wire signed [31:0] a00, a01, a10, a11;
                wire cv, cd;
                bg_dsp_mac_2x2 #(.USE_DSP48E1(`V2_USE_DSP48E1), .ACC_WIDTH(32)) core (
                    .clk(clk), .rst(1'b0), .ce(1'b1),
                    .clear(start),              // START 沿清 acc
                    .in_valid(mac_fire),
                    .in_last(1'b0),
                    .in_shift({m_g, 1'b0}),     // 2*g
                    .bg0(m_bg[2*(2*tp) +: 2]),
                    .bg1(m_bg[2*(2*tp+1) +: 2]),
                    .sign0(m_sign[2*tp]),
                    .sign1(m_sign[2*tp+1]),
                    .last_bg(m_g == 3'd0),
                    .weight_int4(w_int4),
                    .weight0(m_w[8*(2*cp) +: 8]),
                    .weight1(m_w[8*(2*cp+1) +: 8]),
                    .commit_valid(cv), .done(cd),
                    .acc00(a00), .acc01(a01), .acc10(a10), .acc11(a11)
                );
                // token-major 回填: (t,c) -> bit (t*C+c)*32
                assign acc_bus[32*((2*tp)*`V2_C + 2*cp)     +: 32] = a00;  // (t0,c0)
                assign acc_bus[32*((2*tp)*`V2_C + 2*cp+1)   +: 32] = a01;  // (t0,c1)
                assign acc_bus[32*((2*tp+1)*`V2_C + 2*cp)   +: 32] = a10;  // (t1,c0)
                assign acc_bus[32*((2*tp+1)*`V2_C + 2*cp+1) +: 32] = a11;  // (t1,c1)
            end
        end
    endgenerate

    // padding token/channel 输出清 0（context 静态; sum_tile EMIT 期间只读）
    // 用组合门控而非 generate-if: m_count/n_count 是运行期 context 信号
    reg [`V2_P*`V2_C*32-1:0] pad_masked;
    integer mt, ct;
    always @(*) begin
        for (mt = 0; mt < `V2_P; mt = mt + 1)
            for (ct = 0; ct < `V2_C; ct = ct + 1)
                pad_masked[32*(mt*`V2_C+ct) +: 32] =
                    (mt < m_count && ct < n_count)
                        ? acc_bus[32*(mt*`V2_C+ct) +: 32] : 32'd0;
    end
    assign sum_tile = pad_masked;

endmodule

`default_nettype wire
