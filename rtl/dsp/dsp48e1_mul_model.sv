`timescale 1ns/1ps
`default_nettype none

// DSP48E1 subset: P = signed(A[24:0]) * signed(B[17:0]).
// AREG=BREG=MREG=PREG=1; all four clock enables are tied to ce.
// Reset is synchronous, active high, and has priority over ce.
// This is a functional/cycle model, not a delay or full DSP48E1 model.
module dsp48e1_mul_model (
    input  wire                 clk,
    input  wire                 rst,
    input  wire                 ce,
    input  wire signed [24:0]   a,
    input  wire signed [17:0]   b,
    output reg  signed [47:0]   p
);
    reg signed [24:0] a_q;
    reg signed [17:0] b_q;
    reg signed [42:0] m_q;
    wire signed [42:0] product = a_q * b_q;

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
            p   <= {{5{m_q[42]}}, m_q};
        end
    end
endmodule

`default_nettype wire
