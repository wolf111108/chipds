// ============================================================================
// File: v2_pe_acc.sv                       Author: wolf111108
// Contact: github.com/wolf111108/chipds/issues; 2026-11-23; revision: git log.
// EN: One local accumulator, modulo 2^32. Synchronous clear has priority over
//     row shift, then accumulation. FPGA uses one DSP48E1 ALU/PREG.
// 中文：单路 ACC，返回累加值低 32 位。同步清零、下移装入、计算累加依次优先。
//     FPGA 配置使用一颗 DSP48E1 的加法器及反馈寄存器。
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module v2_pe_acc (
    input  wire                 clk,     // Rising-edge clock.
    input  wire                 clear,   // Synchronous zero at this edge.
    input  wire                 enable,  // Add on the active edge.
    input  wire signed [12:0]   term,    // Signed weighted digit product in [-2048,2048].
    input  wire                 row_shift,
    input  wire [31:0]          from_above,
    output wire [31:0]          sum      // ACC32 holds between writes.
);
`ifdef V2_SOFT16_PLANE
    (* use_dsp = "no", use_dsp48 = "no" *) reg signed [15:0] partial_q;
    always @(posedge clk) begin
        if (clear)
            partial_q <= 0;
        else if (row_shift)
            partial_q <= from_above[15:0];
        else if (enable)
            partial_q <= partial_q + term;
    end
    assign sum = {{16{partial_q[15]}}, partial_q};
`elsif BG_PE_BEHAVIORAL
    reg [31:0] acc_q;
    wire [31:0] extended = {{19{term[12]}}, term};
    always @(posedge clk) begin
        if (clear)
            acc_q <= 32'b0;
        else if (row_shift)
            acc_q <= from_above;
        else if (enable)
            acc_q <= acc_q + extended;
    end
    assign sum = acc_q;
`else
    wire [47:0] p;
    // Compute P+C or load A:B through the DSP's internal operand muxes.
    // A:B carries the neighboring PREG directly, without a fabric data mux.
    wire [47:0] shift_value = {{16{from_above[31]}}, from_above};
    DSP48E1 #(
        .AREG(0),
        .ACASCREG(0),
        .BREG(0),
        .BCASCREG(0),
        .CREG(0),
        .DREG(0),
        .ADREG(0),
        .MREG(0),
        .PREG(1),
        .INMODEREG(0),
        .OPMODEREG(0),
        .ALUMODEREG(0),
        .CARRYINREG(0),
        .CARRYINSELREG(0),
        .USE_DPORT("FALSE"),
        .USE_MULT("NONE"),
        .USE_SIMD("ONE48")
    ) u_acc_dsp (
        .CLK(clk),
        .A(shift_value[47:18]),
        .B(shift_value[17:0]),
        .C({{35{term[12]}}, term}),
        .D(25'b0),
        .ACIN(30'b0),
        .BCIN(18'b0),
        .PCIN(48'b0),
        .INMODE(5'b0),
        .OPMODE(row_shift ? 7'b0000011 : 7'b0101100),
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
        .CEM(1'b0),
        .CEP(row_shift || enable),
        .CECTRL(1'b0),
        .CEINMODE(1'b0),
        .CEALUMODE(1'b0),
        .CECARRYIN(1'b0),
        .RSTA(1'b0),
        .RSTB(1'b0),
        .RSTC(1'b0),
        .RSTD(1'b0),
        .RSTM(1'b0),
        .RSTP(clear),
        .RSTCTRL(1'b0),
        .RSTINMODE(1'b0),
        .RSTALUMODE(1'b0),
        .RSTALLCARRYIN(1'b0),
        .P(p)
    );
    assign sum = p[31:0];
`endif
endmodule
`default_nettype wire
