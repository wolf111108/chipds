// INTERFACE EMULATOR ONLY. This is NOT the AMD IP model and is never part
// of the synthesis filelist. Tests AXIS channel independence/reset/layout.
`timescale 1ns/1ps
module vc709_divider(
    input wire aclk,aresetn,
    input wire s_axis_dividend_tvalid,
    output wire s_axis_dividend_tready,
    input wire [55:0] s_axis_dividend_tdata,
    input wire s_axis_divisor_tvalid,
    output wire s_axis_divisor_tready,
    input wire [55:0] s_axis_divisor_tdata,
    output reg m_axis_dout_tvalid,
    input wire m_axis_dout_tready,
    output reg [63:0] m_axis_dout_tdata
);
    reg a_full,b_full;
    reg [49:0] a_q,b_q;
    reg [3:0] delay_q;
    reg calculating;
    reg [31:0] rng=32'h7263849;
    reg [49:0] q_tmp;
    reg [99:0] rem_scaled;
    assign s_axis_dividend_tready=aresetn && !a_full && !calculating && !m_axis_dout_tvalid && rng[2];
    assign s_axis_divisor_tready=aresetn && !b_full && !calculating && !m_axis_dout_tvalid && rng[5];
    always @(posedge aclk) begin
        rng<={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
        if(!aresetn)begin
            a_full<=0;b_full<=0;calculating<=0;delay_q<=0;
            m_axis_dout_tvalid<=0;m_axis_dout_tdata<=0;a_q<=0;b_q<=0;
        end else begin
            if(m_axis_dout_tvalid && m_axis_dout_tready)m_axis_dout_tvalid<=0;
            if(s_axis_dividend_tvalid && s_axis_dividend_tready)begin a_full<=1;a_q<=s_axis_dividend_tdata[49:0];end
            if(s_axis_divisor_tvalid && s_axis_divisor_tready)begin b_full<=1;b_q<=s_axis_divisor_tdata[49:0];end
            if(a_full && b_full && !calculating)begin
                a_full<=0;b_full<=0;calculating<=1;delay_q<=7;
                if(b_q==0)$fatal(1,"stub: divider wrapper must intercept zero divisor");
                q_tmp=a_q/b_q;
                rem_scaled={50'd0,(a_q%b_q)}<<7;
                m_axis_dout_tdata<={6'd0,q_tmp,8'(rem_scaled/b_q)};
            end
            if(calculating)begin
                if(delay_q==0)begin calculating<=0;m_axis_dout_tvalid<=1;end
                else delay_q<=delay_q-1'b1;
            end
        end
    end
endmodule
