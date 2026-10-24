// =====================================================================
// legacy_io_bridge -- 可选兼容外壳（预留, 未实现）
// Spec: docs/spec_v2/01_ARCHITECTURE.md §7
//
// 把旧串行配置/加载转换为 v2 load/cmd, 将结果流转换为旧主机可读格式。
// 旧端口无 ready 时必须规定输入节拍并提供足够缓存; 旧 12bit 权重
// 不能直接当 W8, 须重新量化并生成期望值。旧 200MHz 端口跨域使用
// 异步 FIFO 或完整请求/确认桥, 仅同步 valid 再裸采样宽数据不符合协议。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module legacy_io_bridge (
    input wire clk,
    input wire rst
    // TODO(板级里程碑): 旧串行配置口 / 初始化加载口 / Q_out 兼容输出
);

    // synthesis translate_off
    initial $display("TODO: legacy_io_bridge not implemented (spec 01 §7)");
    // synthesis translate_on

endmodule

`default_nettype wire
