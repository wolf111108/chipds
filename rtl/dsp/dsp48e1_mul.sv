`timescale 1ns/1ps
`default_nettype none

// Backend-independent multiply interface. A sample accepted at E1 (ce &&
// in_valid) appears with out_valid after E3, counting enabled rising edges.
// ce=0 freezes data AND valid. A held out_valid is consumed only when ce=1.
module dsp48e1_mul #(
    parameter integer USE_DSP48E1 = 0
) (
    input  wire                 clk,
    input  wire                 rst,
    input  wire                 ce,
    input  wire                 in_valid,
    input  wire signed [24:0]   a,
    input  wire signed [17:0]   b,
    output wire                 out_valid,
    output wire signed [47:0]   p
);
    reg [2:0] valid_q;
    always @(posedge clk) begin
        if (rst)
            valid_q <= 3'b000;
        else if (ce)
            valid_q <= {valid_q[1:0], in_valid};
    end
    assign out_valid = valid_q[2];

    generate
        if (USE_DSP48E1 == 0) begin : g_model
            dsp48e1_mul_model model (
                .clk(clk), .rst(rst), .ce(ce), .a(a), .b(b), .p(p)
            );
        end else begin : g_primitive
            // Only A[24:0] feeds the multiplier; sign extension documents
            // the intended operand value on the physical 30-bit A port.
            DSP48E1 #(
                .A_INPUT("DIRECT"), .B_INPUT("DIRECT"),
                .AREG(1), .ACASCREG(1), .BREG(1), .BCASCREG(1),
                .MREG(1), .PREG(1),
                .ADREG(0), .DREG(0), .CREG(0),
                .INMODEREG(0), .OPMODEREG(0), .ALUMODEREG(0),
                .CARRYINREG(0), .CARRYINSELREG(0),
                .USE_DPORT("FALSE"), .USE_MULT("MULTIPLY"),
                .USE_SIMD("ONE48"), .USE_PATTERN_DETECT("NO_PATDET")
            ) dsp (
                .CLK(clk), .A({{5{a[24]}}, a}), .B(b), .P(p),
                .ACIN(30'd0), .BCIN(18'd0), .PCIN(48'd0),
                .C(48'd0), .D(25'd0),
                .INMODE(5'b00000), .OPMODE(7'b0000101),
                .ALUMODE(4'b0000), .CARRYINSEL(3'b000),
                .CARRYIN(1'b0), .CARRYCASCIN(1'b0), .MULTSIGNIN(1'b0),
                .CEA1(ce), .CEA2(ce), .CEB1(ce), .CEB2(ce),
                .CEM(ce), .CEP(ce),
                .CEAD(1'b0), .CEALUMODE(1'b0), .CEC(1'b0),
                .CECARRYIN(1'b0), .CECTRL(1'b0), .CED(1'b0),
                .CEINMODE(1'b0),
                .RSTA(rst), .RSTB(rst), .RSTM(rst), .RSTP(rst),
                .RSTALLCARRYIN(1'b0), .RSTALUMODE(1'b0), .RSTC(1'b0),
                .RSTCTRL(1'b0), .RSTD(1'b0), .RSTINMODE(1'b0),
                .ACOUT(), .BCOUT(), .PCOUT(), .CARRYCASCOUT(),
                .CARRYOUT(), .MULTSIGNOUT(), .OVERFLOW(), .UNDERFLOW(),
                .PATTERNDETECT(), .PATTERNBDETECT()
            );
        end
    endgenerate
endmodule

`default_nettype wire
