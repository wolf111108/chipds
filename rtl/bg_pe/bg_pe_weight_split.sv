// =====================================================================
// File: bg_pe_weight_split.sv
// Author: Codex; contact: github.com/wolf111108/chipds/issues
// Date: 2026-11-12; revision: git history.
// WB=2/4/8; DIGITS positive multiple of 8/WB. Combinational adapter.
// Dense W4/W8 interpretation; only highest BG is signed. No abs conversion.
// Number of physical BG lanes is fixed; logical channels depend on mode.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
module bg_pe_weight_split #(
    parameter integer WB = 4,
    parameter integer DIGITS = 256
) (
    input wire weight_int4, // 1: low nibble of each input byte; 0: signed INT8.
    input wire [8*(DIGITS/((WB == 8) ? 1 : (4/WB)))-1:0] weights, // LSB-first independent full weights.
    output wire [WB*DIGITS-1:0] w, // Consecutive BGs per logical output channel.
    output wire [DIGITS-1:0] w_signed, // Only highest BG signed in each channel.
    output wire [3*DIGITS-1:0] weight_shift // 0/2/4/6 or 0/4; wiring metadata only.
);
    genvar digit;
    generate
        for (digit = 0; digit < DIGITS; digit = digit + 1) begin : g_digit
            localparam integer N4 = (WB == 8) ? 1 : 4/WB;
            localparam integer N8 = 8/WB;
            localparam integer SHIFT4 = (digit%N4)*WB;
            localparam integer SHIFT8 = (digit%N8)*WB;
            if (WB == 8) begin : g_int8
                assign w[digit*WB +: WB] = weight_int4 ?
                    {{4{weights[digit*8+3]}}, weights[digit*8 +: 4]} :
                    weights[digit*8 +: 8];
            end else begin : g_groups
                assign w[digit*WB +: WB] = weight_int4 ?
                    weights[(digit/N4)*8+(digit%N4)*WB +: WB] :
                    weights[(digit/N8)*8+(digit%N8)*WB +: WB];
            end
            assign w_signed[digit] = weight_int4 ?
                (digit%N4 == N4-1) : (digit%N8 == N8-1);
            assign weight_shift[digit*3 +: 3] = weight_int4 ? SHIFT4[2:0] : SHIFT8[2:0];
        end
    endgenerate
`ifndef SYNTHESIS
    initial begin
        if ((WB != 2 && WB != 4 && WB != 8) || DIGITS < 1 || DIGITS%(8/WB) != 0) begin
            $fatal(1, "bg_pe_weight_split: unsupported WB or DIGITS");
        end
    end
`endif
endmodule
`default_nettype wire
