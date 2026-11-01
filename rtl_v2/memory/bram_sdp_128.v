// =====================================================================
// File: bram_sdp_128.v
// Author: Codex (OpenAI); contact: github.com/wolf111108/chipds/issues
// Revision: git log -- rtl_v2/memory/bram_sdp_128.v
// Date: 2026-11-01
// Function: replaceable 128-bit synchronous simple-dual-port RAM.
// Parameters: DEPTH>=1 (default768), ADDR_W=max(1,clog2(DEPTH)),
// USE_BRAM_IP=0 behavioral/inferred RAM, 1 generated BMG adapter.
// Clock: rising edge, common read/write clock. No content/output reset.
// Timing/verification: docs/rtl_v2/BRAM_BACKEND.md; sim_v2/run.py bram.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module bram_sdp_128 #(
    parameter integer DEPTH = 768,
    parameter integer ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
    parameter integer USE_BRAM_IP = 0
) (
    // Single rising-edge clock for both ports.
    input  wire                  clk,
    // Write at this edge when wr_en and the corresponding strobe are high.
    input  wire                  wr_en,
    // Address counts 128-bit words; must be < DEPTH on an enabled access.
    input  wire [ADDR_W-1:0]     wr_addr,
    // Byte zero occupies bits [7:0].
    input  wire [127:0]          wr_data,
    // One active-high enable per byte; zero is a no-op write.
    input  wire [15:0]           wr_strb,
    // Accept a read at this edge; output updates after the same edge.
    input  wire                  rd_en,
    // Word address, sampled only when rd_en=1.
    input  wire [ADDR_W-1:0]     rd_addr,
    // One synchronous read stage; holds when rd_en=0. No ready/valid here.
    output wire [127:0]          rd_data
);
    generate
        if (USE_BRAM_IP == 0) begin : g_model
            bram_sdp_128_model #(
                .DEPTH(DEPTH),
                .ADDR_W(ADDR_W)
            ) u_bram_sdp_128_model (
                .clk(clk),
                .wr_en(wr_en),
                .wr_addr(wr_addr),
                .wr_data(wr_data),
                .wr_strb(wr_strb),
                .rd_en(rd_en),
                .rd_addr(rd_addr),
                .rd_data(rd_data)
            );
        end else begin : g_ip
            bram_sdp_128_ip #(
                .DEPTH(DEPTH),
                .ADDR_W(ADDR_W)
            ) u_bram_sdp_128_ip (
                .clk(clk),
                .wr_en(wr_en),
                .wr_addr(wr_addr),
                .wr_data(wr_data),
                .wr_strb(wr_strb),
                .rd_en(rd_en),
                .rd_addr(rd_addr),
                .rd_data(rd_data)
            );
        end
    endgenerate

`ifndef SYNTHESIS
    initial begin
        if ((DEPTH < 1) || (ADDR_W != ((DEPTH > 1) ? $clog2(DEPTH) : 1)))
            $fatal(1, "bram_sdp_128: invalid depth/address width");
        if ((USE_BRAM_IP != 0) && (USE_BRAM_IP != 1))
            $fatal(1, "bram_sdp_128: USE_BRAM_IP must be 0 or 1");
    end
    always @(posedge clk) begin
        if (wr_en && ({{(32-ADDR_W){1'b0}}, wr_addr} >= $unsigned(DEPTH)))
            $fatal(1, "bram_sdp_128: write address outside depth");
        if (rd_en && ({{(32-ADDR_W){1'b0}}, rd_addr} >= $unsigned(DEPTH)))
            $fatal(1, "bram_sdp_128: read address outside depth");
        // Cross-port same-address writes are outside the portable contract.
        // Fail rather than depending on FPGA-specific collision settings.
        if (wr_en && (|wr_strb) && rd_en && (wr_addr == rd_addr))
            $fatal(1, "bram_sdp_128: read/write address collision");
    end
`endif
endmodule

`default_nettype wire
