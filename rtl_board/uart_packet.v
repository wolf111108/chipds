// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// Fixed 32-byte stop-and-wait protocol. CRC16/CCITT-FALSE covers bytes
// 2..29. Incomplete frames expire; CRC failures cause no bus side effect.
// GAP_CYCLES exceeds the maximum normal inter-byte pause (default 1s).
module uart_packet #(
    parameter integer GAP_CYCLES = 100000000
) (
    input wire clk,
    input wire rst,
    input wire [7:0] rx_data,
    input wire rx_valid,
    input wire rx_error,
    output wire rx_ready,
    output wire [7:0] tx_data,
    output wire tx_valid,
    input wire tx_ready,
    output wire req_valid,
    input wire req_ready,
    output wire [223:0] req_body,
    input wire rsp_valid,
    output wire rsp_ready,
    input wire [15:0] rsp_code,
    input wire [127:0] rsp_data,
    input wire [15:0] rsp_aux
);
    localparam [2:0] S_RX=0,S_REQ=1,S_WAIT=2,S_CRC=3,S_TX=4;
    reg [2:0] pkt_cs;
    reg [255:0] frame_q, reply_q;
    reg [5:0] index_q;
    reg [15:0] crc_q;
    reg [31:0] gap_q;
    function [15:0] crc_byte;
        input [15:0] crc;
        input [7:0] b;
        reg [15:0] v;
        integer j;
        begin
            v=crc^{b,8'b0};
            for(j=0;j<8;j=j+1) v=v[15] ? (v<<1)^16'h1021 : v<<1;
            crc_byte=v;
        end
    endfunction
    wire [15:0] reply_crc = crc_byte(crc_q,reply_q[index_q*8 +: 8]);
    assign rx_ready = !rst && (pkt_cs==S_RX);
    assign req_valid = !rst && (pkt_cs==S_REQ);
    assign req_body = frame_q[239:16];
    assign rsp_ready = !rst && (pkt_cs==S_WAIT);
    assign tx_valid = !rst && (pkt_cs==S_TX);
    assign tx_data = reply_q[index_q*8 +: 8];
    always @(posedge clk) begin
        if (rst) begin
            pkt_cs<=S_RX;
            frame_q<=0;
            reply_q<=0;
            index_q<=0;
            crc_q<=16'hffff;
            gap_q<=0;
        end else begin
            case(pkt_cs)
                S_RX: begin
                    if (rx_error || (gap_q>=GAP_CYCLES)) begin
                        index_q<=0;
                        gap_q<=0;
                        crc_q<=16'hffff;
                    end else if (rx_valid) begin
                        gap_q<=0;
                        case(index_q)
                            0: if(rx_data==8'ha5) begin frame_q[7:0]<=rx_data;index_q<=1;end
                            1: if(rx_data==8'h5a) begin
                                frame_q[15:8]<=rx_data;index_q<=2;crc_q<=16'hffff;
                            end else if(rx_data!=8'ha5) index_q<=0;
                            31: begin
                                frame_q[255:248]<=rx_data;
                                // Populate echoed identity once; fill response data later.
                                reply_q<=0;
                                reply_q[15:0]<=16'ha55a;
                                reply_q[23:16]<=8'd1;
                                reply_q[31:24]<=frame_q[31:24]|8'h80;
                                reply_q[47:32]<=frame_q[47:32];
                                reply_q[95:64]<=frame_q[95:64];
                                if ({rx_data,frame_q[247:240]} != crc_q) begin
                                    reply_q[63:48]<=16'd1;
                                    crc_q<=16'hffff;
                                    index_q<=2;
                                    pkt_cs<=S_CRC;
                                end else pkt_cs<=S_REQ;
                            end
                            default: begin
                                frame_q[index_q*8 +: 8]<=rx_data;
                                if(index_q<30) crc_q<=crc_byte(crc_q,rx_data);
                                index_q<=index_q+1'b1;
                            end
                        endcase
                    end else if(index_q!=0) gap_q<=gap_q+1'b1;
                end
                S_REQ: if(req_ready) pkt_cs<=S_WAIT;
                S_WAIT: if(rsp_valid) begin
                    reply_q[63:48]<=rsp_code;
                    reply_q[223:96]<=rsp_data;
                    reply_q[239:224]<=rsp_aux;
                    crc_q<=16'hffff;
                    index_q<=2;
                    pkt_cs<=S_CRC;
                end
                S_CRC: begin
                    crc_q<=reply_crc;
                    if(index_q==29) begin
                        reply_q[255:240]<=reply_crc;
                        index_q<=0;
                        pkt_cs<=S_TX;
                    end else index_q<=index_q+1'b1;
                end
                S_TX: if(tx_ready) begin
                    if(index_q==31) begin
                        index_q<=0;
                        crc_q<=16'hffff;
                        gap_q<=0;
                        pkt_cs<=S_RX;
                    end else index_q<=index_q+1'b1;
                end
                default: pkt_cs<=S_RX;
            endcase
        end
    end
endmodule

`default_nettype wire
