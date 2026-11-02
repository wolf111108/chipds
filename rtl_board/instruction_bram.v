// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// 128-bit words, synchronous reads. A small resettable validity bitmap
// prevents execution of unwritten RAM without resetting BRAM contents.
// wr_addr/rd_addr are byte addresses, checked by caller and defensively here.
module instruction_bram #(
    parameter integer WORDS=256
) (
    input wire clk,
    input wire rst,
    input wire wr_en,
    input wire [31:0] wr_addr,
    input wire [127:0] wr_data,
    input wire rd_en,
    input wire [31:0] rd_addr,
    output reg rd_valid,
    output reg [127:0] rd_data,
    output reg rd_initialized
);
    (* ram_style="block" *) reg [127:0] memory[0:WORDS-1];
    reg [WORDS-1:0] valid_q;
    wire wr_ok=wr_addr[3:0]==0 && wr_addr<WORDS*16;
    wire rd_ok=rd_addr[3:0]==0 && rd_addr<WORDS*16;
    always @(posedge clk) begin
        if(!rst && wr_en && wr_ok) memory[wr_addr>>4]<=wr_data;
        if(!rst && rd_en && rd_ok) rd_data<=memory[rd_addr>>4];
    end
    always @(posedge clk) begin
        if(rst) begin valid_q<=0;rd_valid<=0;rd_initialized<=0;end
        else begin
            rd_valid<=rd_en;
            if(wr_en && wr_ok) valid_q[wr_addr>>4]<=1;
            if(rd_en) rd_initialized<=rd_ok ? valid_q[rd_addr>>4] : 1'b0;
        end
    end
`ifndef SYNTHESIS
    always @(posedge clk) if(!rst && wr_en && rd_en)
        $fatal(1,"instruction_bram: host write during execution is forbidden");
`endif
endmodule

`default_nettype wire
