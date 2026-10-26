// =====================================================================
// result_reader -- 冻结 acc tile 的按坐标读出与参数配对
// Spec: docs/spec_v2/03_MODULES.md M10；输出顺序: t 外循环、c 内循环。
//
// 使用 (t,c) 索引 + 一个输出保持寄存器，不整体移位 P*C*32 结果。
// 预取下一元素仅在寄存器空或当前 qin fire 时允许；计数按 qin fire
// 推进（不按外部 out fire）。first=(t=0,c=0), last=(t=M-1,c=N-1)。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module result_reader (
    input  wire                        clk,
    input  wire                        rst,
    // ---- 控制上下文 -------------------------------------------------
    input  wire [`V2_CMD_W-1:0]        context,       // static: 锁定的 cmd
    input  wire                        start,         // event: 清游标
    input  wire                        emit_enable,   // level: EMIT 阶段
    // ---- 冻结数据（static, EMIT 期间只读） ---------------------------
    input  wire [`V2_P*`V2_C*32-1:0]   sum_tile,      // bit (t*C+c)*32
    input  wire [64*`V2_C-1:0]         qtable,        // [64*c+:64] = QPARAM[c]
    // ---- 输出通道 ---------------------------------------------------
    output wire                        qin_valid,
    input  wire                        qin_ready,
    output reg  [`V2_QIN_W-1:0]        qin_payload,    // meta82+acc+bias+exp+fmt
    output wire                        reader_empty    // G04: 公开验收端口
);
    // ---- 从 context 提取 shape（cmd 布局见 02 §3） -------------------
    wire [31:0] m_base = context[55:24];
    wire [31:0] n_base = context[87:56];
    wire [3:0]  m_count = context[91:88];
    wire [8:0]  n_count = context[100:92];
    wire [3:0]  out_int4 = (context[122:119] == 4'd4);

    // ------------------------------------------------------------------
    // TODO(V3/V4): (t,c) 双重循环状态机
    //  游标 (t,c) 从 (0,0) 起，qin fire 后 c++、溢出回卷 t++；
    //  meta = {last, first, n_base+c, m_base+t, job_id}（LSB-first, 82bit）;
    //  qin_payload = {meta, acc, bias, scale_exp, out_int4};
    //  acc  = sum_tile[(t*C+c)*32 +: 32];
    //  bias = signed32'(qtable[64*c +: 32]);
    //  exp  = signed7'(qtable[64*c+32 +: 7]);
    //  emit_enable=0 或全部交付后 qin_valid=0;
    //  reader_empty = (已交付 M*N && 输出寄存器空)。
    wire reader_empty = 1'b1;               // 占位
    assign qin_valid = 1'b0;                // 占位

    // synthesis translate_off
    initial $display("TODO: result_reader not implemented (spec M10)");
    // synthesis translate_on

endmodule

`default_nettype wire
