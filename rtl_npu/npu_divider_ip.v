// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// AMD Divider Generator High_Radix, signed50/signed50, fractional8,
// Blocking with output TREADY. Positive unsigned48 inputs are zero-extended
// into signed50 (56-bit AXIS ports). DOUT is 64 bits: quotient[57:8].
// High_Radix has no integer remainder output. Reconstruct exact remainder
// from captured quotient*denominator, in separate registered stages.
// rst is stretched internally to satisfy the IP's >=2-clock reset rule.
module npu_divider_ip (
    input wire clk,
    input wire rst,
    input wire in_valid,
    output wire in_ready,
    input wire [47:0] numerator,
    input wire [47:0] denominator,
    output wire out_valid,
    input wire out_ready,
    output reg [47:0] quotient,
    output reg [47:0] remainder,
    output reg divzero
);
    localparam [2:0] S_IDLE=0,S_SEND=1,S_WAIT=2,S_PRODUCT=3,S_REM=4,S_OUT=5;
    reg [2:0] div_cs,reset_q;
    reg [47:0] numerator_q,denominator_q;
    reg [95:0] product_q;
    reg a_sent_q,b_sent_q;
    wire ip_reset_n=!rst && (reset_q==0);
    wire a_valid=ip_reset_n && div_cs==S_SEND && !a_sent_q;
    wire b_valid=ip_reset_n && div_cs==S_SEND && !b_sent_q;
    wire a_ready,b_ready,ip_valid;
    wire ip_ready=ip_reset_n && div_cs==S_WAIT;
    wire [55:0] a_data={8'd0,numerator_q};
    wire [55:0] b_data={8'd0,denominator_q};
    wire [63:0] ip_data;
    wire [95:0] exact_remainder={48'd0,numerator_q}-product_q;
    assign in_ready=ip_reset_n && div_cs==S_IDLE;
    assign out_valid=ip_reset_n && div_cs==S_OUT;
    vc709_divider u_vc709_divider (
        .aclk(clk),.aresetn(ip_reset_n),
        .s_axis_dividend_tvalid(a_valid),.s_axis_dividend_tready(a_ready),.s_axis_dividend_tdata(a_data),
        .s_axis_divisor_tvalid(b_valid),.s_axis_divisor_tready(b_ready),.s_axis_divisor_tdata(b_data),
        .m_axis_dout_tvalid(ip_valid),.m_axis_dout_tready(ip_ready),.m_axis_dout_tdata(ip_data)
    );
    always @(posedge clk) begin
        if(rst) reset_q<=3'b111;
        else reset_q<={reset_q[1:0],1'b0};
        if(rst) begin
            div_cs<=S_IDLE;
            numerator_q<=0;
            denominator_q<=0;
            product_q<=0;
            quotient<=0;
            remainder<=0;
            divzero<=0;
            a_sent_q<=0;
            b_sent_q<=0;
        end else begin
            case(div_cs)
                S_IDLE: if(in_valid && in_ready) begin
                    numerator_q<=numerator;
                    denominator_q<=denominator;
                    a_sent_q<=0;
                    b_sent_q<=0;
                    divzero<=denominator==0;
                    if(denominator==0) begin quotient<=48'hffffffffffff;remainder<=numerator;div_cs<=S_OUT;end
                    else div_cs<=S_SEND;
                end
                S_SEND: begin
                    if(a_valid && a_ready)a_sent_q<=1;
                    if(b_valid && b_ready)b_sent_q<=1;
                    if((a_sent_q || a_ready)&&(b_sent_q || b_ready))div_cs<=S_WAIT;
                end
                S_WAIT: if(ip_valid) begin quotient<=ip_data[55:8];div_cs<=S_PRODUCT;end
                S_PRODUCT: begin product_q<=quotient*denominator_q;div_cs<=S_REM;end
                S_REM: begin remainder<=exact_remainder[47:0];div_cs<=S_OUT;end
                S_OUT: if(out_ready)div_cs<=S_IDLE;
                default:div_cs<=S_IDLE;
            endcase
        end
    end
`ifndef SYNTHESIS
    always @(posedge clk) if(ip_reset_n) begin
        if(div_cs==S_WAIT && ip_valid && ip_data[63:56]!=0)
            $fatal(1,"npu_divider_ip: unexpected result layout/overflow");
        if(div_cs==S_REM && (product_q>{48'd0,numerator_q} || exact_remainder>={48'd0,denominator_q}))
            $fatal(1,"npu_divider_ip: quotient/remainder identity failed");
    end
`endif
endmodule

`default_nettype wire
