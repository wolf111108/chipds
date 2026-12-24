// ============================================================================
// File: v2_pe_dsp.sv                       Author: wolf111108
// Contact: github.com/wolf111108/chipds/issues; 2026-11-23; revision: git log.
// EN: Fixed packed A*B. Positive A (21 bits), B (16 bits), latency two edges.
//     No parameters. MREG and PREG run every clock. Valid travels separately.
// 中文：固定格式无符号打包乘法。DSP 内乘积和输出各寄存一拍，无参数。
//     每拍采样；结果的有效性由簇外的有效信号保证。
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module v2_pe_dsp (
    input  wire         clk,      // Rising-edge core clock.
    input  wire [20:0]  a,        // Two magnitude digits at bit 0/18.
    input  wire [15:0]  b,        // Up to three weight magnitudes at bit 0/6/12.
`ifdef V2_ROW_ZERO_GATE
    input  wire         ce_m,     // E2 MREG clock enable.
    input  wire         ce_p,     // E3 PREG clock enable.
`endif
    output wire [47:0]  product   // Product of the input sampled two edges ago (E2/E3).
);
`ifdef BG_PE_BEHAVIORAL
    reg [36:0] multiply_q;
    reg [47:0] product_q;
`ifdef V2_ROW_ZERO_GATE
    always @(posedge clk) begin
        if (ce_m)
            multiply_q <= a * b;
        if (ce_p)
            product_q <= {11'b0, multiply_q};
    end
`else
    always @(posedge clk) begin
        multiply_q <= a * b;
        product_q <= {11'b0, multiply_q};
    end
`endif
    assign product = product_q;
`else
    // X/Y=M, Z=0. E2 captures M, E3 captures P.
    DSP48E1 #(
        .A_INPUT("DIRECT"),
        .B_INPUT("DIRECT"),
        .AREG(0),
        .ACASCREG(0),
        .BREG(0),
        .BCASCREG(0),
        .CREG(0),
        .DREG(0),
        .ADREG(0),
        .MREG(1),
        .PREG(1),
        .INMODEREG(0),
        .OPMODEREG(0),
        .ALUMODEREG(0),
        .CARRYINREG(0),
        .CARRYINSELREG(0),
        .USE_DPORT("FALSE"),
        .USE_MULT("MULTIPLY"),
        .USE_SIMD("ONE48")
    ) u_mul_dsp (
        .CLK(clk),
        .A({9'b0, a}),
        .B({2'b0, b}),
        .C(48'b0),
        .D(25'b0),
        .ACIN(30'b0),
        .BCIN(18'b0),
        .PCIN(48'b0),
        .INMODE(5'b0),
        .OPMODE(7'b0000101),
        .ALUMODE(4'b0),
        .CARRYINSEL(3'b0),
        .CARRYIN(1'b0),
        .CARRYCASCIN(1'b0),
        .MULTSIGNIN(1'b0),
        .CEA1(1'b0),
        .CEA2(1'b0),
        .CEB1(1'b0),
        .CEB2(1'b0),
        .CEC(1'b0),
        .CED(1'b0),
        .CEAD(1'b0),
`ifdef V2_ROW_ZERO_GATE
        .CEM(ce_m),
        .CEP(ce_p),
`else
        .CEM(1'b1),
        .CEP(1'b1),
`endif
        .CECTRL(1'b0),
        .CEINMODE(1'b0),
        .CEALUMODE(1'b0),
        .CECARRYIN(1'b0),
        .RSTA(1'b0),
        .RSTB(1'b0),
        .RSTC(1'b0),
        .RSTD(1'b0),
        .RSTM(1'b0),
        .RSTP(1'b0),
        .RSTCTRL(1'b0),
        .RSTINMODE(1'b0),
        .RSTALUMODE(1'b0),
        .RSTALLCARRYIN(1'b0),
        .P(product)
    );
`endif
endmodule
`default_nettype wire
