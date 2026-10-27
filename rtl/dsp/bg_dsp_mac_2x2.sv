// =====================================================================
// File: bg_dsp_mac_2x2.sv
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl/dsp/bg_dsp_mac_2x2.sv
// Date: 2026-10-27
// Parameters: USE_DSP48E1=0/1 (default0); ACC_WIDTH>=11 (default32).
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// Four independent accumulators around one packed DSP multiply.
// in_shift is the mathematical bit weight (e.g. 2*BG_index), not a latency.
// in_last marks the last transaction of a sum; last_bg marks the lowest BG.
// clear aborts pending work and clears all sums, even with ce=0.
// commit_valid/done are one-clock events; product pipeline valid holds on ce=0.
module bg_dsp_mac_2x2 #(
    parameter integer USE_DSP48E1 = 0,
    parameter integer ACC_WIDTH = 32
) (
    // Core rising-edge clock; spec 08 timing budget.
    input  wire                         clk,
    // Synchronous active-high reset; cancels valid/ownership.
    input  wire                         rst,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                         ce,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                         clear,
    // Producer valid; holds with payload until ready or reset.
    input  wire                         in_valid,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                         in_last,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire [4:0]                   in_shift,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire [1:0]                   bg0,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire [1:0]                   bg1,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                         sign0,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                         sign1,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                         last_bg,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                         weight_int4,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire signed [7:0]            weight0,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire signed [7:0]            weight1,
    // Producer valid; holds with payload until ready or reset.
    output reg                          commit_valid,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output reg                          done,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output reg signed [ACC_WIDTH-1:0]   acc00,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output reg signed [ACC_WIDTH-1:0]   acc01,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output reg signed [ACC_WIDTH-1:0]   acc10,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output reg signed [ACC_WIDTH-1:0]   acc11
);
    wire flush = rst | clear;
    wire product_valid;
    wire signed [10:0] p00, p01, p10, p11;
    bg_dsp_pack_2x2 #(.USE_DSP48E1(USE_DSP48E1)) u_bg_dsp_pack_2x2 (
        .clk(clk),
        .rst(flush),
        .ce(ce),
        .in_valid(in_valid),
        .bg0(bg0),
        .bg1(bg1),
        .sign0(sign0),
        .sign1(sign1),
        .last_bg(last_bg),
        .weight_int4(weight_int4),
        .weight0(weight0),
        .weight1(weight1),
        .out_valid(product_valid),
        .product00(p00),
        .product01(p01),
        .product10(p10),
        .product11(p11)
    );

    reg [4:0] shift_q [0:2];
    reg [2:0] last_q;
    integer stage;
    always @(posedge clk) begin
        if (flush) begin
            last_q <= 3'b0;
            for (stage = 0; stage < 3; stage = stage + 1)
                shift_q[stage] <= 5'd0;
        end else if (ce) begin
            last_q <= {last_q[1:0], in_last};
            shift_q[0] <= in_shift;
            for (stage = 1; stage < 3; stage = stage + 1)
                shift_q[stage] <= shift_q[stage-1];
        end
    end

    // Extend BEFORE shifting. Accumulation is signed, wrapping arithmetic.
    wire signed [ACC_WIDTH-1:0] e00 = $signed({{(ACC_WIDTH-11){p00[10]}}, p00});
    wire signed [ACC_WIDTH-1:0] e01 = $signed({{(ACC_WIDTH-11){p01[10]}}, p01});
    wire signed [ACC_WIDTH-1:0] e10 = $signed({{(ACC_WIDTH-11){p10[10]}}, p10});
    wire signed [ACC_WIDTH-1:0] e11 = $signed({{(ACC_WIDTH-11){p11[10]}}, p11});

    always @(posedge clk) begin
        if (flush) begin
            acc00 <= '0;
            acc01 <= '0;
            acc10 <= '0;
            acc11 <= '0;
            commit_valid <= 1'b0;
            done <= 1'b0;
        end else begin
            commit_valid <= 1'b0;
            done <= 1'b0;
            if (ce && product_valid) begin
                acc00 <= acc00 + (e00 <<< shift_q[2]);
                acc01 <= acc01 + (e01 <<< shift_q[2]);
                acc10 <= acc10 + (e10 <<< shift_q[2]);
                acc11 <= acc11 + (e11 <<< shift_q[2]);
                commit_valid <= 1'b1;
                done <= last_q[2];
            end
        end
    end

    `ifndef SYNTHESIS
    initial begin
        if (ACC_WIDTH < 11)
            $fatal(1, "ACC_WIDTH must be at least 11");
    end
    always @(posedge clk) begin
        if (!flush && ce && in_valid && {27'd0, in_shift} > $unsigned(ACC_WIDTH-11))
            $fatal(1, "in_shift can overflow a single widened product");
    end
    `endif
endmodule

`default_nettype wire
