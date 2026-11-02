// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// USE_IP=0 is the synthesizable radix-2 fallback; USE_IP=1 requires the
// generated AMD High_Radix core and npu_divider_ip.v. No silent fallback.
module npu_divider #(
    parameter integer USE_IP=0
) (
    input wire clk,
    input wire rst,
    input wire in_valid,
    output wire in_ready,
    input wire [47:0] numerator,
    input wire [47:0] denominator,
    output wire out_valid,
    input wire out_ready,
    output wire [47:0] quotient,
    output wire [47:0] remainder,
    output wire divzero
);
    generate if(USE_IP==0) begin:g_rtl
        udiv_iter #(.WIDTH(48)) u_udiv_iter (
            .clk(clk),.rst(rst),.in_valid(in_valid),.in_ready(in_ready),
            .numerator(numerator),.denominator(denominator),
            .out_valid(out_valid),.out_ready(out_ready),
            .quotient(quotient),.remainder(remainder),.divzero(divzero)
        );
    end else begin:g_ip
        npu_divider_ip u_npu_divider_ip (
            .clk(clk),.rst(rst),.in_valid(in_valid),.in_ready(in_ready),
            .numerator(numerator),.denominator(denominator),
            .out_valid(out_valid),.out_ready(out_ready),
            .quotient(quotient),.remainder(remainder),.divzero(divzero)
        );
    end endgenerate
endmodule

`default_nettype wire
