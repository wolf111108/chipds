// =====================================================================
// File: bg_dsp_pack_2x2.sv
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl/dsp/bg_dsp_pack_2x2.sv
// Date: 2026-10-27
// Parameters: USE_DSP48E1=0/1 (default0).
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// One DSP multiply computes the outer product of two token BGs and two
// output-channel weights at the SAME K index. BG inputs follow ED_mux:
// negative-activation BGs have already been complemented, but NOT incremented.
// last_bg means lowest-significance activation BG, not last K/transaction.
// weight_int4=1: signed weight[3:0]; weight[7:4] is ignored.
// weight_int4=0: full signed INT8. No weight-BG splitting is required.
module bg_dsp_pack_2x2 #(
    parameter integer USE_DSP48E1 = 0
) (
    // Core rising-edge clock; spec 08 timing budget.
    input  wire                 clk,
    // Synchronous active-high reset; cancels valid/ownership.
    input  wire                 rst,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                 ce,
    // Producer valid; holds with payload until ready or reset.
    input  wire                 in_valid,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire [1:0]           bg0,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire [1:0]           bg1,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                 sign0,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                 sign1,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                 last_bg,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                 weight_int4,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire signed [7:0]    weight0,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire signed [7:0]    weight1,
    // Producer valid; holds with payload until ready or reset.
    output wire                 out_valid,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output wire signed [10:0]   product00,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output wire signed [10:0]   product01,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output wire signed [10:0]   product10,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output wire signed [10:0]   product11
);
    wire [2:0] d0 = {1'b0, bg0} + {2'b00, (sign0 & last_bg)};
    wire [2:0] d1 = {1'b0, bg1} + {2'b00, (sign1 & last_bg)};
    wire signed [7:0] w0 = weight_int4 ? $signed({{4{weight0[3]}}, weight0[3:0]}) : weight0;
    wire signed [7:0] w1 = weight_int4 ? $signed({{4{weight1[3]}}, weight1[3:0]}) : weight1;

    // Bias only the low weight: u0 = signed(w0) + 128, in [0,255].
    // XOR of the sign bit implements this exact eight-bit offset conversion.
    wire [7:0] u0 = {~w0[7], w0[6:0]};
    // A = d0 + d1*2^20, positive and <= 4 + 4*2^20.
    wire signed [24:0] packed_a = $signed({2'b00, d1, 17'b0, d0});
    // B = u0 + w1*2^10, fitting signed 18 bits, including w1=-128.
    wire signed [17:0] packed_b = $signed({w1, 2'b00, u0});
    wire signed [47:0] packed_p;

    dsp48e1_mul #(.USE_DSP48E1(USE_DSP48E1)) u_dsp48e1_mul (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .a(packed_a),
        .b(packed_b),
        .out_valid(out_valid),
        .p(packed_p)
    );

    // Sideband metadata advances under exactly the same reset/CE as the DSP.
    reg [2:0] d0_q [0:2];
    reg [2:0] d1_q [0:2];
    reg [2:0] sign0_q;
    reg [2:0] sign1_q;
    integer stage;
    always @(posedge clk) begin
        if (rst) begin
            sign0_q <= 3'b0;
            sign1_q <= 3'b0;
            for (stage = 0; stage < 3; stage = stage + 1) begin
                d0_q[stage] <= 3'b0;
                d1_q[stage] <= 3'b0;
            end
        end else if (ce) begin
            sign0_q <= {sign0_q[1:0], sign0};
            sign1_q <= {sign1_q[1:0], sign1};
            d0_q[0] <= d0;
            d1_q[0] <= d1;
            for (stage = 1; stage < 3; stage = stage + 1) begin
                d0_q[stage] <= d0_q[stage-1];
                d1_q[stage] <= d1_q[stage-1];
            end
        end
    end

    // P = d0*u0 + d0*w1*2^10 + d1*u0*2^20 + d1*w1*2^30.
    // Each unsigned low-weight product is <=1020, each signed high-weight
    // product is in [-512,508]. Negative lane 1 borrows into the upper pair.
    wire [9:0] biased00 = packed_p[9:0];
    wire signed [9:0] raw01 = $signed(packed_p[19:10]);
    wire signed [47:0] upper_pair = (packed_p >>> 20)
                                      + (raw01[9] ? 48'sd1 : 48'sd0);
    wire [9:0] biased10 = upper_pair[9:0];
    // Correct the upper pair BEFORE slicing: a borrow can cross an all-zero
    // lane 2, including the d1=4,w0=w1=-128 corner.
    wire signed [9:0] raw11 = $signed(upper_pair[19:10]);

    wire signed [10:0] offset0 = $signed({1'b0, d0_q[2], 7'b0});
    wire signed [10:0] offset1 = $signed({1'b0, d1_q[2], 7'b0});
    wire signed [10:0] raw00 = $signed({1'b0, biased00}) - offset0;
    wire signed [10:0] raw10 = $signed({1'b0, biased10}) - offset1;
    wire signed [10:0] wide01 = $signed({raw01[9], raw01});
    wire signed [10:0] wide11 = $signed({raw11[9], raw11});

    // Negate only after extending to 11 bits: -(-512)=+512 needs 11 bits.
    assign product00 = sign0_q[2] ? -raw00 : raw00;
    assign product01 = sign0_q[2] ? -wide01 : wide01;
    assign product10 = sign1_q[2] ? -raw10 : raw10;
    assign product11 = sign1_q[2] ? -wide11 : wide11;
endmodule

`default_nettype wire
