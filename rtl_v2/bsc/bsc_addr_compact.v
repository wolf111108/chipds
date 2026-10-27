// =====================================================================
// File: bsc_addr_compact.v
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl_v2/bsc/bsc_addr_compact.v
// Date: 2026-10-27
// Parameters: P=2/4/8 (default8), C=16..256 step16 (default256),
// USE_DSP48E1=0/1 (default0); fixed geometry: config_v2.vh.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
// =====================================================================
// bsc_addr_compact -- 根据 keep/rank 形成有序地址表（纯组合）
// Spec: docs/spec_v2/03_MODULES.md M06；对应论文 C3。
//
// addr_list[4*i+:4] = 第 i 个有效 K 下标；前 edn 项严格递增，
// 其余槽必须为 0 但不消费；地址 0 是合法项，不是空哨兵。
// 可直接实现 scatter，或适配旧 Address_Router 四层压缩网络——
// 输出顺序必须等价于严格递增。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"

module bsc_addr_compact (
    input  wire [15:0]                     keep,        // 来自 bsc_zero_mask
    input  wire [79:0]                     rank,        // 来自 bsc_zero_mask（exclusive prefix）
    output wire [63:0]                     addr_list    // 16 槽 x 4bit
);
    // ------------------------------------------------------------------
    // 实现依据 spec 03 M06：对每个 keep[k]=1 写 addr_list[rank[k]*4 +: 4]=k。
    // rank 为 exclusive 前缀 => 被保留 k 的写地址互异，无写冲突。
    // 未写槽保持默认 0；数量由外部 edn 解释，地址 0 是合法项。
    // 组合 for 边界为常数 16，综合为并行 scatter 网络。
    // ------------------------------------------------------------------
    reg [63:0] addr_list_d;
    integer    k_index;                           // 必须容纳 16：4bit 计数器会回绕
    always @(*) begin
        addr_list_d = 64'd0;                          // 未写槽必须为 0
        for (k_index = 0; k_index < 16; k_index = k_index + 1)
            if (keep[k_index])
                addr_list_d[rank[5*k_index +: 5]*4 +: 4] = k_index[3:0];
    end
    assign addr_list = addr_list_d;

endmodule

`default_nettype wire
