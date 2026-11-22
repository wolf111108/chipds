// =====================================================================
// File: bg_pe_accumulate.sv
// Author: Codex; contact: github.com/wolf111108/chipds/issues
// Date: 2026-11-12; revision: git history.
// R/C positive; PW=5/7; ACC_W=32; shift=0..10 for current ACT12 contract.
// Consumes E4 products on E5, retains one sum per physical BG product lane.
// Weight-BG shift/reduction is deliberately outside this module.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
module bg_pe_accumulate #(
    parameter integer R = 8,
    parameter integer C = 256,
    parameter integer PW = 7,
    parameter integer ACC_W = 32,
    parameter integer USE_DSP_ACC = 0,
    parameter integer RESET_SHIFT = 1
) (
    input wire clk, // Core clock.
    input wire rst, // Synchronous reset/clear, overrides ce.
    input wire ce, // Same enable as upstream tile, including stalls.
    input wire product_valid, // E4 valid; consumed only when ce=1.
    input wire [R*C*PW-1:0] products, // Signed row-major products.
    input wire [5*R-1:0] act_shift, // At E1: row's mathematical activation bit weight.
    output reg commit_valid, // One-cycle retirement pulse; zero under stall.
    output wire [R*C*ACC_W-1:0] sums // Stable until a valid product retires/reset.
);
    reg [5*R-1:0] shift_q [0:3];
    integer stage;
    always @(posedge clk) begin
        commit_valid <= !rst && ce && product_valid;
        // A grouped sum clear can coincide with E1 of the first post-reset
        // beat. Capture its shift; upstream validity guards the E5 write.
        if ((RESET_SHIFT != 0) && rst) begin
            for (stage = 0; stage < 4; stage = stage + 1)
                shift_q[stage] <= '0;
        end else if (ce) begin
            shift_q[0] <= act_shift;
            for (stage = 1; stage < 4; stage = stage + 1)
                shift_q[stage] <= shift_q[stage-1];
        end
    end
    genvar row_index, col_index;
    generate
        for (row_index=0; row_index<R; row_index=row_index+1) begin : g_row
            for (col_index=0; col_index<C; col_index=col_index+1) begin : g_col
                localparam integer LANE = row_index*C+col_index;
                wire signed [PW-1:0] product = products[LANE*PW +: PW];
                wire signed [ACC_W-1:0] extended = {{(ACC_W-PW){product[PW-1]}}, product};
                wire signed [ACC_W-1:0] term = extended <<< shift_q[3][row_index*5 +: 5];
                if (USE_DSP_ACC) begin : g_dsp
                    // X=0, Y=C, Z=P feedback. PREG captures this beat on E5.
                    wire [47:0] operand = {{(48-ACC_W){term[ACC_W-1]}}, term};
                    wire [47:0] acc;
                    DSP48E1 #(
                        .USE_MULT("NONE"), .USE_SIMD("ONE48"), .USE_DPORT("FALSE"),
                        .AREG(0), .ACASCREG(0), .BREG(0), .BCASCREG(0),
                        .CREG(0), .DREG(0), .ADREG(0), .MREG(0), .PREG(1),
                        .INMODEREG(0), .OPMODEREG(0), .ALUMODEREG(0),
                        .CARRYINREG(0), .CARRYINSELREG(0)
                    ) u_acc_dsp (
                        .CLK(clk), .C(operand), .P(acc), .CEP(ce && product_valid), .RSTP(rst),
                        .OPMODE(7'b0101100), .ALUMODE(4'b0000), .INMODE(5'd0),
                        .A(30'd0), .B(18'd0), .D(25'd0), .ACIN(30'd0), .BCIN(18'd0), .PCIN(48'd0),
                        .CARRYINSEL(3'd0), .CARRYIN(1'b0), .CARRYCASCIN(1'b0), .MULTSIGNIN(1'b0),
                        .CEA1(1'b0), .CEA2(1'b0), .CEB1(1'b0), .CEB2(1'b0), .CEC(1'b0),
                        .CED(1'b0), .CEAD(1'b0), .CEM(1'b0), .CECTRL(1'b0), .CEINMODE(1'b0),
                        .CEALUMODE(1'b0), .CECARRYIN(1'b0), .RSTA(1'b0), .RSTB(1'b0),
                        .RSTC(1'b0), .RSTD(1'b0), .RSTM(1'b0), .RSTINMODE(1'b0),
                        .RSTCTRL(1'b0), .RSTALUMODE(1'b0), .RSTALLCARRYIN(1'b0)
                    );
                    assign sums[LANE*ACC_W +: ACC_W] = acc[ACC_W-1:0];
                end else begin : g_soft
                    (* use_dsp = "no" *) reg [ACC_W-1:0] acc;
                    always @(posedge clk) begin
                        if (rst) acc <= '0;
                        else if (ce && product_valid) acc <= acc + term;
                    end
                    assign sums[LANE*ACC_W +: ACC_W] = acc;
                end
            end
        end
    endgenerate
`ifndef SYNTHESIS
    initial begin
        if (ACC_W < PW || R < 1 || C < 1 || (USE_DSP_ACC && ACC_W > 48)) begin
            $fatal(1, "bg_pe_accumulate: invalid dimensions");
        end
    end
`endif
endmodule
`default_nettype wire
