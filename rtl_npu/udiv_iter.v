// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// Unsigned restoring division, WIDTH enabled steps per accepted request.
// One in flight. Output and divzero held until ready. No / operator in RTL.
module udiv_iter #(
    parameter integer WIDTH=48
) (
    input wire clk,
    input wire rst,
    input wire in_valid,
    output wire in_ready,
    input wire [WIDTH-1:0] numerator,
    input wire [WIDTH-1:0] denominator,
    output reg out_valid,
    input wire out_ready,
    output reg [WIDTH-1:0] quotient,
    output reg [WIDTH-1:0] remainder,
    output reg divzero
);
    localparam integer CW=$clog2(WIDTH+1);
    reg busy_q;
    reg [CW-1:0] steps_q;
    reg [WIDTH-1:0] denom_q, quotient_q, rem_q;
    wire [WIDTH:0] trial={rem_q,quotient_q[WIDTH-1]};
    wire take=trial>={1'b0,denom_q};
    wire [WIDTH:0] reduced=take ? trial-{1'b0,denom_q}:trial;
    wire [WIDTH-1:0] qnext={quotient_q[WIDTH-2:0],take};
    assign in_ready=!rst && !busy_q && !out_valid;
    always @(posedge clk) begin
        if(rst) begin
            busy_q<=0;
            steps_q<=0;
            denom_q<=0;
            quotient_q<=0;
            rem_q<=0;
            out_valid<=0;
            quotient<=0;
            remainder<=0;
            divzero<=0;
        end else begin
            if(out_valid && out_ready) out_valid<=0;
            if(in_valid && in_ready) begin
                denom_q<=denominator;
                quotient_q<=numerator;
                rem_q<=0;
                steps_q<=WIDTH;
                divzero<=denominator==0;
                if(denominator==0) begin
                    quotient<={WIDTH{1'b1}};
                    remainder<=numerator;
                    out_valid<=1;
                end else busy_q<=1;
            end
            if(busy_q) begin
                quotient_q<=qnext;
                rem_q<=reduced[WIDTH-1:0];
                steps_q<=steps_q-1'b1;
                if(steps_q==1) begin
                    busy_q<=0;
                    quotient<=qnext;
                    remainder<=reduced[WIDTH-1:0];
                    out_valid<=1;
                end
            end
        end
    end
`ifndef SYNTHESIS
    initial if(WIDTH<2) $fatal(1,"udiv_iter: WIDTH must be >=2");
`endif
endmodule

`default_nettype wire
