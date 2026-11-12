`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// File: bg_pe_dsp.sv
// Author: Codex; contact: github.com/wolf111108/chipds/issues
// Date: 2026-11-12; revision: git history; parameters: none.
// Rising-edge clk; synchronous rst overrides both stage enables.
// Signed a/b, 48-bit modular c/p; see docs/experiments/BG_PE_DSE.md.
// Fixed two-stage signed 25-by-18 DSP backend; P = A*B + C.
// ============================================================================
module bg_pe_dsp (
    input  wire               clk,
    input  wire               rst,
    input  wire               ce_m, // E2 enable for multiply and correction.
    input  wire               ce_p, // E3 enable for DSP ALU output.
    input  wire signed [24:0]  a,
    input  wire signed [17:0]  b,
    input  wire [47:0]         c,
    output wire [47:0]         p
);
`ifdef BG_PE_BEHAVIORAL
    // Lightweight simulation only. Vivado implementation uses the primitive below.
    reg signed [42:0] multiply_m;
    reg [47:0] correction_m;
    reg [47:0] result_p;

    always @(posedge clk) begin
        if (rst) begin
            multiply_m <= 43'sd0;
            correction_m <= 48'd0;
            result_p <= 48'd0;
        end else begin
            if (ce_m) begin
                multiply_m <= a * b;
                correction_m <= c;
            end
            if (ce_p) begin
                result_p <= {{5{multiply_m[42]}}, multiply_m} + correction_m;
            end
        end
    end
    assign p = result_p;
`else
    // The vendor primitive attributes are fixed for this single operation.
    DSP48E1 #(
        .A_INPUT("DIRECT"),
        .B_INPUT("DIRECT"),
        .AREG(0),
        .ACASCREG(0),
        .BREG(0),
        .BCASCREG(0),
        .MREG(1),
        .PREG(1),
        .CREG(1),
        .DREG(0),
        .ADREG(0),
        .INMODEREG(0),
        .OPMODEREG(0),
        .ALUMODEREG(0),
        .CARRYINREG(0),
        .CARRYINSELREG(0),
        .USE_DPORT("FALSE"),
        .USE_MULT("MULTIPLY"),
        .USE_SIMD("ONE48")
    ) u_dsp48e1 (
        .CLK(clk),
        .A({{5{a[24]}}, a}),
        .B(b),
        .C(c),
        .D(25'd0),
        .ACIN(30'd0),
        .BCIN(18'd0),
        .PCIN(48'd0),
        .INMODE(5'd0),
        .OPMODE(7'b0110101),
        .ALUMODE(4'b0000),
        .CARRYINSEL(3'd0),
        .CARRYIN(1'b0),
        .CARRYCASCIN(1'b0),
        .MULTSIGNIN(1'b0),
        .CEA1(1'b0),
        .CEA2(1'b0),
        .CEB1(1'b0),
        .CEB2(1'b0),
        .CEM(ce_m),
        .CEP(ce_p),
        .CEC(ce_m),
        .CEAD(1'b0),
        .CED(1'b0),
        .CEINMODE(1'b0),
        .CECTRL(1'b0),
        .CEALUMODE(1'b0),
        .CECARRYIN(1'b0),
        .RSTA(1'b0),
        .RSTB(1'b0),
        .RSTM(rst),
        .RSTP(rst),
        .RSTC(rst),
        .RSTD(1'b0),
        .RSTINMODE(1'b0),
        .RSTCTRL(1'b0),
        .RSTALUMODE(1'b0),
        .RSTALLCARRYIN(1'b0),
        .P(p),
        .ACOUT(),
        .BCOUT(),
        .PCOUT(),
        .MULTSIGNOUT(),
        .CARRYCASCOUT(),
        .CARRYOUT(),
        .PATTERNDETECT(),
        .PATTERNBDETECT(),
        .OVERFLOW(),
        .UNDERFLOW()
    );
`endif
endmodule

`default_nettype wire
