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
    // TODO(V2): scatter 压缩
    //  reg [63:0] list;
    //  list = 64'd0;                          // 默认全 0
    //  for (k=0; k<16; k=k+1)
    //      if (keep[k]) list[rank[5*k+:5]*4 +:4] = k[3:0];
    //  assign addr_list = list;
    // rank 为 exclusive 前缀 => 天然无写冲突。
    // 若适配旧 Address_Router：需把 keep=0 的槽从网络剔除，并保证
    // 输出前 edn 项严格递增、后续槽为 0。

    assign addr_list = 64'd0; // 占位

endmodule

`default_nettype wire
