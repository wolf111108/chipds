// =====================================================================
// File: dsp48e1_mul_model.sv
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl/dsp/dsp48e1_mul_model.sv
// Date: 2026-10-27
// Parameters: none locally; profile definitions documented in spec 00.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// DSP48E1 subset: P = signed(A[24:0]) * signed(B[17:0]).
// AREG=BREG=MREG=PREG=1; all four clock enables are tied to ce.
// Reset is synchronous, active high, and has priority over ce.
// This is a functional/cycle model, not a delay or full DSP48E1 model.
module dsp48e1_mul_model (
    // Core rising-edge clock; spec 08 timing budget.
    input  wire                 clk,
    // Synchronous active-high reset; cancels valid/ownership.
    input  wire                 rst,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire                 ce,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire signed [24:0]   a,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    input  wire signed [17:0]   b,
    // CE-qualified DSP data/control; docs/DSP_PACKING_CN.md and header below.
    output reg  signed [47:0]   p
);
    reg signed [24:0] a_q;
    reg signed [17:0] b_q;
    reg signed [42:0] m_q;
    // Match operand types; sign extension preserves the 25x18 product.
    wire signed [24:0] b_extended = $signed({{7{b_q[17]}}, b_q});
    wire signed [42:0] product = a_q * b_extended;

    always @(posedge clk) begin
        if (rst) begin
            a_q <= 25'sd0;
            b_q <= 18'sd0;
            m_q <= 43'sd0;
            p   <= 48'sd0;
        end else if (ce) begin
            a_q <= a;
            b_q <= b;
            m_q <= product;
            p   <= $signed({{5{m_q[42]}}, m_q});
        end
    end
endmodule

`default_nettype wire
