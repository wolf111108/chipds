// =====================================================================
// job_controller -- 系统状态机与任务生命周期
// Spec: docs/spec_v2/03_MODULES.md M01；状态图: 04_STATES_TIMING.md §1
//
// IDLE -> CHECK -> START -> RUN -> DRAIN -> EMIT -> STATUS -> IDLE
//  CHECK: 先版本/reserved, 再数量与 base+count-1 溢出, 再模式,
//         最后逐通道扫描 qtable 指数/reserved（首个错误定码）。
//  pending = issued_packs - retired_packs; DRAIN 需 input_closed &&
//           pending==0 && join_empty && pipe_empty && frontend_idle。
//  计数器在 cmd fire 清零, status 创建时用 next 值冻结（含当沿 fire）。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module job_controller (
    input  wire                     clk,
    input  wire                     rst,
    // ---- 对外通道 ---------------------------------------------------
    input  wire                     cmd_valid,
    output wire                     cmd_ready,
    input  wire [`V2_CMD_W-1:0]     cmd_payload,
    output wire                     status_valid,
    input  wire                     status_ready,
    output reg  [`V2_STATUS_W-1:0]  status_payload,
    // ---- 装载仲裁（load 优先于 cmd） ---------------------------------
    input  wire                     load_valid,    // 存在未决 load
    input  wire                     load_idle,     // 无未完成写/响应
    output wire                     load_enable,
    output wire                     busy,
    // ---- CHECK 输入 --------------------------------------------------
    input  wire [64*`V2_C-1:0]      qtable,        // static
    // ---- 广播 --------------------------------------------------------
    output reg  [`V2_CMD_W-1:0]     context,       // static: 锁定到 status fire
    output wire                     start,         // event: 仅 START 一拍
    output wire                     run_enable,
    output wire                     mac_enable,
    output wire                     emit_enable,
    // ---- 事件/电平输入 -----------------------------------------------
    input  wire                     tile_issued_valid,  // event strobe (G02)
    input  wire [26:0]              tile_issued,        // seq16,edn5,kvc5,final1
    input  wire                     issue_fire,
    input  wire                     mac_retire,
    input  wire                     join_empty,
    input  wire                     pipe_empty,
    input  wire                     frontend_idle,
    input  wire                     out_fire,
    input  wire                     out_last,
    input  wire                     out_stall
);
    localparam S_IDLE=3'd0, S_CHECK=3'd1, S_START=3'd2, S_RUN=3'd3,
               S_DRAIN=3'd4, S_EMIT=3'd5, S_STATUS=3'd6;

    reg [2:0] state_q, state_d;
    // TODO: CHECK 逐通道扫描游标、错误码选择、pending 计数、
    //       busy_cycles/output_stall_cycles/issued/retired/skipped/output_count
    //       统计寄存器、context 锁存与释放。

    // ------------------------------------------------------------------
    // TODO(V4): 按 04 §1 实现状态机、校验顺序、关闭判定与 status 组装。
    //  要点:
    //   - cmd_ready = (state==IDLE) && load_idle && !load_valid;
    //   - CHECK 扫描延迟依赖 n_count, 不得写成固定一拍;
    //   - start 仅在 START 状态为 1; 非法 CHECK 不发 start, 转 STATUS 带错误码;
    //   - DRAIN 禁止 RUN 旁路跳 EMIT; 只用已锁定 input_closed 和当前计数判断;
    //   - status 创建用 next 计数; STATUS 期间 status 保持, load/cmd_ready=0。

    assign start = (state_q == S_START);
    assign run_enable  = (state_q == S_RUN);
    assign mac_enable  = (state_q == S_RUN) || (state_q == S_DRAIN);
    assign emit_enable = (state_q == S_EMIT);
    assign busy = (state_q != S_IDLE);

    always @(posedge clk) begin
        if (rst) state_q <= S_IDLE;
        else     state_q <= state_d;
    end
    assign state_d = state_q; // 占位: 按 04 §1 转移表实现
    assign cmd_ready = 1'b0;         // 占位
    assign status_valid = 1'b0;      // 占位
    assign load_enable = 1'b0;       // 占位

    // synthesis translate_off
    initial $display("TODO: job_controller not implemented (spec M01)");
    // synthesis translate_on

endmodule

`default_nettype wire
