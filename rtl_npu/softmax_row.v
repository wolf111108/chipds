// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// Base-2 integer approximation, not floating exp(x). Contract:
// e[i]=(1<<32) >> (max(x)-x[i]) for differences <=32, otherwise zero.
// y[i]=RNE(4095*e[i]/sum(e)), stored unsigned12. Full signed INT8 input.
// N=1..N_MAX<=512, complete-row buffering, input gaps/output backpressure.
// cmd_len must be valid; controller validates it before cmd_valid.
module softmax_row #(
    parameter integer N_MAX=512,
    parameter integer USE_DIV_IP=0
) (
    input wire clk,
    input wire rst,
    input wire cmd_valid,
    output wire cmd_ready,
    input wire [9:0] cmd_len,
    input wire in_valid,
    output wire in_ready,
    input wire signed [7:0] in_data,
    output wire out_valid,
    input wire out_ready,
    output wire [11:0] out_data,
    output wire out_last
);
    localparam [3:0] S_IDLE=0,S_FILL=1,S_RD=2,S_SUM=3,S_DIV_RD=4,
                     S_DIV_SEND=5,S_DIV_WAIT=6,S_OUT=7;
    reg [3:0] sm_cs;
    reg [9:0] len_q,index_q;
    reg signed [7:0] max_q;
    (* ram_style="block" *) reg signed [7:0] row_mem[0:N_MAX-1];
    reg signed [7:0] sample_q;
    reg [47:0] sum_q;
    reg [11:0] result_q;
    wire signed [8:0] difference=$signed({max_q[7],max_q})-$signed({sample_q[7],sample_q});
    wire [47:0] exponent=(difference>32) ? 48'd0 : (48'h100000000 >> difference);
    wire [47:0] scaled=(exponent<<12)-exponent;
    wire div_in_ready,div_out_valid,div_zero;
    wire [47:0] div_q,div_rem;
    wire div_in_valid=!rst && (sm_cs==S_DIV_SEND);
    wire div_out_ready=!rst && (sm_cs==S_DIV_WAIT);
    wire [48:0] twice_rem={div_rem,1'b0};
    wire round_up=(twice_rem>{1'b0,sum_q}) ||
                  ((twice_rem=={1'b0,sum_q}) && div_q[0]);
    wire [48:0] rounded={1'b0,div_q}+{{48{1'b0}},round_up};
    assign cmd_ready=!rst && (sm_cs==S_IDLE);
    assign in_ready=!rst && (sm_cs==S_FILL);
    assign out_valid=!rst && (sm_cs==S_OUT);
    assign out_data=result_q;
    assign out_last=index_q==len_q-1'b1;
    npu_divider #(.USE_IP(USE_DIV_IP)) u_npu_divider (
        .clk(clk),.rst(rst),.in_valid(div_in_valid),.in_ready(div_in_ready),
        .numerator(scaled),.denominator(sum_q),.out_valid(div_out_valid),
        .out_ready(div_out_ready),.quotient(div_q),.remainder(div_rem),.divzero(div_zero)
    );
    // Synchronous row-memory port; contents are never reset.
    always @(posedge clk) begin
        if(!rst && in_valid && in_ready) row_mem[index_q]<=in_data;
        if(!rst && ((sm_cs==S_RD)||(sm_cs==S_DIV_RD))) sample_q<=row_mem[index_q];
    end
    always @(posedge clk) begin
        if(rst) begin
            sm_cs<=S_IDLE;
            len_q<=0;
            index_q<=0;
            max_q<=-8'sd128;
            sum_q<=0;
            result_q<=0;
        end else begin
            case(sm_cs)
                S_IDLE: if(cmd_valid) begin
                    len_q<=cmd_len;
                    index_q<=0;
                    max_q<=-8'sd128;
                    sum_q<=0;
                    sm_cs<=S_FILL;
                end
                S_FILL: if(in_valid) begin
                    if(in_data>max_q) max_q<=in_data;
                    if(index_q==len_q-1'b1) begin index_q<=0;sm_cs<=S_RD;end
                    else index_q<=index_q+1'b1;
                end
                S_RD: sm_cs<=S_SUM;
                S_SUM: begin
                    sum_q<=sum_q+exponent;
                    if(index_q==len_q-1'b1) begin index_q<=0;sm_cs<=S_DIV_RD;end
                    else begin index_q<=index_q+1'b1;sm_cs<=S_RD;end
                end
                S_DIV_RD: sm_cs<=S_DIV_SEND;
                S_DIV_SEND: if(div_in_ready) sm_cs<=S_DIV_WAIT;
                S_DIV_WAIT: if(div_out_valid) begin
                    result_q<=div_zero ? 12'd0 : ((rounded>4095) ? 12'd4095 : rounded[11:0]);
                    sm_cs<=S_OUT;
                end
                S_OUT: if(out_ready) begin
                    if(index_q==len_q-1'b1) sm_cs<=S_IDLE;
                    else begin index_q<=index_q+1'b1;sm_cs<=S_DIV_RD;end
                end
                default: sm_cs<=S_IDLE;
            endcase
        end
    end
`ifndef SYNTHESIS
    initial if(N_MAX<1 || N_MAX>512) $fatal(1,"softmax_row: N_MAX in 1..512");
    always @(posedge clk) if(!rst && cmd_valid && cmd_ready && (cmd_len==0 || cmd_len>N_MAX))
        $fatal(1,"softmax_row: invalid length");
`endif
endmodule

`default_nettype wire
