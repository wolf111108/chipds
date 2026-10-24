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

module bsc_zero_mask (
    // ---- 原始 tile 输入（act_rsp 数据段） --------------------------
    input  wire [2*`V2_PT-1:0]      raw_bg,        // lane l => raw_bg[2*l+:2]
    input  wire [`V2_PT-1:0]        sign,          // lane l => sign[l]
    // ---- job 上下文 ------------------------------------------------
    input  wire [`V2_P-1:0]         token_mask,    // 有效=1
    input  wire [15:0]              k_mask,        // 有效=1
    input  wire [2:0]               bg_index,      // 数学位权 g；g==0 为最低组
    input  wire                     skip_enable,   // 0=保留全部有效 K
    // ---- 输出 ------------------------------------------------------
    output wire [2*`V2_PT-1:0]      normalized_bg, // 取反+mask，尚未加一
    output wire [`V2_PT-1:0]        masked_sign,   // mask 后的原符号
    output wire [15:0]              keep,          // 共享保留判定
    output wire [79:0]              rank,          // exclusive prefix (16*5)
    output wire [4:0]               edn            // sum(keep), 0..16
);
    // ------------------------------------------------------------------
    // TODO(V2): 数值正规化 + 共享判零 + 前缀和
    //  1) lane_valid[l] = token_mask[t] && k_mask[k]，l=t*T+k；
    //  2) normalized_bg[2l+:2] = lane_valid ? (raw ^ (sign ? 2'b11 : 2'b00)) : 2'b00;
    //     masked_sign[l] = lane_valid ? sign[l] : 1'b0;
    //  3) D[l] = {1'b0, normalized_bg[2l+:2]} + {2'b00, masked_sign[l] & (bg_index==0)};
    //     nonzero[l] = (D != 0);   // 注意负数最低组 raw=11 -> bg=00, D=1
    //  4) keep[k] = k_mask[k] && ( skip_enable ? OR_t(token_mask[t] && nonzero) : 1'b1 );
    //  5) rank: 逐 k 累加 keep 的 exclusive 前缀（组合加法树即可）；
    //     edn = rank[5*16-1 -: 5] + keep[15] 的和，即 sum(keep)。
    // 参考旧 rtl/digit_sparsity_detector.v 的前缀树数据组织，但判零判式
    // 必须含最低组 +1 补偿，不得照抄旧完整判式。

    // 占位：综合期不得残留未驱动输出
    assign normalized_bg = {2*`V2_PT{1'b0}};
    assign masked_sign   = {`V2_PT{1'b0}};
    assign keep          = 16'd0;
    assign rank          = 80'd0;
    assign edn           = 5'd0;

endmodule

`default_nettype wire
