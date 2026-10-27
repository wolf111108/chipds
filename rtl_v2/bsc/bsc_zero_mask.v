// =====================================================================
// File: bsc_zero_mask.v
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl_v2/bsc/bsc_zero_mask.v
// Date: 2026-10-27
// Parameters: P=2/4/8 (default8), C=16..256 step16 (default256),
// USE_DSP48E1=0/1 (default0); fixed geometry: config_v2.vh.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
// =====================================================================
// bsc_zero_mask -- 补偿感知的共享 keep、前缀 rank 与 EDN（纯组合）
// Spec: docs/spec_v2/03_MODULES.md M05；数学: 00_SCOPE_NUMERICS.md §3
//
// 输入 tile 的 lane 编号: lane = t*T + k (lane0 在低位)。
// normalized_bg: 负数取反(padding 置零)、尚未加一；加一和乘积符号恢复
// 由既有 bg_dsp_pack_2x2 内部完成，本模块不得重复执行。
// keep[k] = k_mask[k] && OR_t(token_mask[t] && (D_g[t,k] != 0))；
// D_g = normalized_bg + (sign && g==0)，负数最低组 raw=11 -> D=1 必须保留。
// skip_enable=0 时 keep=k_mask（数值不变），normalized 输出不受影响。
// rank 为 exclusive prefix: rank[5*k+:5] = sum(keep[j], j<k)。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"

module bsc_zero_mask (
    // ---- 原始 tile 输入（act_rsp 数据段） --------------------------
    input  wire [2*`V2_PT-1:0]             raw_bg,        // lane l => raw_bg[2*l+:2]
    input  wire [`V2_PT-1:0]               sign,          // lane l => sign[l]
    // ---- job 上下文 ------------------------------------------------
    input  wire [`V2_P-1:0]                token_mask,    // 有效=1
    input  wire [15:0]                     k_mask,        // 有效=1
    input  wire [2:0]                      bg_index,      // 数学位权 g；g==0 为最低组
    input  wire                            skip_enable,   // 0=保留全部有效 K
    // ---- 输出 ------------------------------------------------------
    output wire [2*`V2_PT-1:0]             normalized_bg, // 取反+mask，尚未加一
    output wire [`V2_PT-1:0]               masked_sign,   // mask 后的原符号
    output wire [15:0]                     keep,          // 共享保留判定
    output wire [79:0]                     rank,          // exclusive prefix (16*5)
    output wire [4:0]                      edn            // sum(keep), 0..16
);
    // ------------------------------------------------------------------
    // 实现依据 spec 00 §3（BG 数学含义）与 03 M05。纯组合，无时钟。
    //
    // lane 编号 l = t*T + k（lane0 在低位）。逐 lane 三件事：
    //   ① lane_valid[l] = token_mask[t] && k_mask[k]
    //   ② normalized_bg[2l+:2] = lane_valid ? (raw_g ^ (s ? 2'b11 : 2'b00)) : 2'b00
    //      masked_sign[l]       = lane_valid ? s : 1'b0
    //      （取反一次；+1 与符号恢复由 bg_dsp_pack_2x2 完成，不得重复）
    //   ③ D[l] = bg + (s && g==0)   —— 含最低组 +1 补偿的有效系数 0..4
    //      nonzero[l] = (D != 0)    —— 负数最低组 raw=11 -> bg=00 -> D=1，保留
    // ------------------------------------------------------------------
    wire lane_valid [`V2_PT-1:0];
    wire lane_nonzero [`V2_PT-1:0];

    genvar l;
    generate
        for (l = 0; l < `V2_PT; l = l + 1) begin : lane_norm
            wire        t_sel = token_mask[l / `V2_T];         // token_mask[t]
            wire        k_sel = k_mask[l % `V2_T];           // k_mask[k]
            wire [1:0] raw_g  = raw_bg[2*l +: 2];
            wire       s_l    = sign[l];
            wire [1:0] bg_eff = raw_g ^ (s_l ? 2'b11 : 2'b00);

            assign lane_valid[l]   = t_sel && k_sel;
            assign normalized_bg[2*l +: 2] = lane_valid[l] ? bg_eff : 2'b00;
            assign masked_sign[l]  = lane_valid[l] ? s_l : 1'b0;
            // D = bg + (s && g==0)：padding lane 的 bg/sign 均为 0，天然 D=0
            // D is a sum of unsigned, nonnegative terms; its zero test needs
            // only an OR. Retain negative LSB raw=11 (BG=0, compensation=1).
            assign lane_nonzero[l] = (|normalized_bg[2*l +: 2])
                                  || (masked_sign[l] && (bg_index == 3'd0));
        end
    endgenerate

    // ------------------------------------------------------------------
    // keep[k] = k_mask[k] && ( skip_enable
    //                           ? OR_t(token_mask[t] && nonzero[t,k])
    //                           : 1 )
    // nonzero 已含 token/k mask（padding lane 恒 D=0），OR 不受 padding 污染。
    // ------------------------------------------------------------------
    wire keep_any [15:0];
    genvar kk, ti;
    generate
        for (kk = 0; kk < `V2_T; kk = kk + 1) begin : keep_gen
            wire [`V2_P-1:0] token_nonzero;
            for (ti = 0; ti < `V2_P; ti = ti + 1) begin : g_token
                assign token_nonzero[ti] = lane_nonzero[ti*`V2_T + kk];
            end
            assign keep_any[kk] = |token_nonzero;
            assign keep[kk] = k_mask[kk] && (skip_enable ? keep_any[kk] : 1'b1);
        end
    endgenerate

    // ------------------------------------------------------------------
    // rank[5*k+:5] = sum(keep[j], j<k)   exclusive prefix
    // edn          = sum(keep)           0..16
    // 顺序累加的组合 for（常量边界 16），综合为前缀加法链。
    // ------------------------------------------------------------------
    reg [4:0] prefix_count;
    reg [79:0] rank_d;
    reg [4:0]  edn_d;
    integer ki;
    always @(*) begin
        prefix_count = 5'd0;
        rank_d     = 80'd0;
        edn_d      = 5'd0;
        for (ki = 0; ki < 16; ki = ki + 1) begin
            rank_d[5*ki +: 5] = prefix_count;      // exclusive：先存再累加
            prefix_count = prefix_count + {4'd0, keep[ki]};
        end
        edn_d = prefix_count;                       // 循环结束即 sum(keep)
    end
    assign rank = rank_d;
    assign edn  = edn_d;

endmodule

`default_nettype wire
