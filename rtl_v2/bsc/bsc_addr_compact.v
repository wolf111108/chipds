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

module bsc_addr_compact (
    input  wire [15:0] keep,        // 来自 bsc_zero_mask
    input  wire [79:0] rank,        // 来自 bsc_zero_mask（exclusive prefix）
    output wire [63:0] addr_list    // 16 槽 x 4bit
);
    // ------------------------------------------------------------------
    // 实现依据 spec 03 M06：对每个 keep[k]=1 写 addr_list[rank[k]*4 +: 4]=k。
    // rank 为 exclusive 前缀 => 被保留 k 的写地址互异，无写冲突。
    // 未写槽保持默认 0；数量由外部 edn 解释，地址 0 是合法项。
    // 组合 for 边界为常数 16，综合为并行 scatter 网络。
    // ------------------------------------------------------------------
    reg [63:0] list;
    integer    k_c;                           // 必须容纳 16：4bit 计数器会回绕
    always @(*) begin
        list = 64'd0;                          // 未写槽必须为 0
        for (k_c = 0; k_c < 16; k_c = k_c + 1)
            if (keep[k_c])
                list[rank[5*k_c +: 5]*4 +: 4] = k_c;
    end
    assign addr_list = list;

endmodule

`default_nettype wire
