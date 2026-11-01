// =====================================================================
// File: bram_sdp_128_model.v
// Author: Codex (OpenAI); contact: github.com/wolf111108/chipds/issues
// Revision: git log -- rtl_v2/memory/bram_sdp_128_model.v
// Date: 2026-11-01
// Function: portable synchronous 128-bit RAM with byte write enables.
// Parameters: DEPTH>=1 (default768), ADDR_W=max(1,clog2(DEPTH)).
// Clock/reset: common rising-edge clock; no reset or zero initialization.
// Contract/checks: bram_sdp_128; docs/rtl_v2/BRAM_BACKEND.md.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module bram_sdp_128_model #(
    parameter integer DEPTH = 768,
    parameter integer ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1
) (
    // All accesses are synchronous to this clock.
    input  wire                  clk,
    // Write port: word address, LSB-first bytes, active-high byte strobes.
    input  wire                  wr_en,
    input  wire [ADDR_W-1:0]     wr_addr,
    input  wire [127:0]          wr_data,
    input  wire [15:0]           wr_strb,
    // Read port: capture address at edge; hold rd_data while disabled.
    input  wire                  rd_en,
    input  wire [ADDR_W-1:0]     rd_addr,
    output reg  [127:0]          rd_data
);
    // Vivado RAM inference hint, isolated in the replaceable memory backend.
    // It does not alter simulation or guarantee a particular BRAM count.
    (* ram_style = "block" *) reg [127:0] memory [0:DEPTH-1];
    integer byte_index;
    always @(posedge clk) begin
        if (wr_en) begin
            for (byte_index = 0; byte_index < 16; byte_index = byte_index + 1) begin
                if (wr_strb[byte_index])
                    memory[wr_addr][8*byte_index +: 8] <= wr_data[8*byte_index +: 8];
            end
        end
        if (rd_en)
            rd_data <= memory[rd_addr];
    end
endmodule

`default_nettype wire
