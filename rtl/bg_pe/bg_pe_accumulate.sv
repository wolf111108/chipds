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
(* use_dsp = "no" *)
module bg_pe_accumulate #(
    parameter integer R = 8,
    parameter integer C = 256,
    parameter integer PW = 7,
    parameter integer ACC_W = 32
) (
    input wire clk, // Core clock.
    input wire rst, // Synchronous reset/clear, overrides ce.
    input wire ce, // Same enable as upstream tile, including stalls.
    input wire product_valid, // E4 valid; consumed only when ce=1.
    input wire [R*C*PW-1:0] products, // Signed row-major products.
    input wire [5*R-1:0] act_shift, // At E1: row's mathematical activation bit weight.
    output reg commit_valid, // One-cycle retirement pulse; zero under stall.
    output reg [R*C*ACC_W-1:0] sums // Stable until a valid product retires/reset.
);
    reg [5*R-1:0] shift_q [0:3];
    integer stage;
    always @(posedge clk) begin
        if (rst) begin
            commit_valid <= 1'b0;
            for (stage = 0; stage < 4; stage = stage + 1) begin
                shift_q[stage] <= '0;
            end
        end else begin
            commit_valid <= ce && product_valid;
            if (ce) begin
                shift_q[0] <= act_shift;
                for (stage = 1; stage < 4; stage = stage + 1) begin
                    shift_q[stage] <= shift_q[stage-1];
                end
            end
        end
    end
    // One packed register bank avoids thousands of separate top-level bus
    // drivers in simulation; synthesis still creates R*C independent adders.
    integer row_index, col_index;
    function automatic signed [ACC_W-1:0] extend_product(input [PW-1:0] value);
        extend_product = {{(ACC_W-PW){value[PW-1]}}, value};
    endfunction
    always @(posedge clk) begin
        if (rst) begin
            sums <= '0;
        end else if (ce && product_valid) begin
            for (row_index=0; row_index<R; row_index=row_index+1) begin
                for (col_index=0; col_index<C; col_index=col_index+1) begin
                    sums[(row_index*C+col_index)*ACC_W +: ACC_W] <=
                        sums[(row_index*C+col_index)*ACC_W +: ACC_W] +
                        (extend_product(products[(row_index*C+col_index)*PW +: PW])
                            <<< shift_q[3][row_index*5 +: 5]);
                end
            end
        end
    end
`ifndef SYNTHESIS
    initial begin
        if (ACC_W < PW || R < 1 || C < 1) begin
            $fatal(1, "bg_pe_accumulate: invalid dimensions");
        end
    end
`endif
endmodule
`default_nettype wire
