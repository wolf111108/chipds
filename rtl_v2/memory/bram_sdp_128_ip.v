// =====================================================================
// File: bram_sdp_128_ip.v
// Author: Codex (OpenAI); contact: github.com/wolf111108/chipds/issues
// Revision: git log -- rtl_v2/memory/bram_sdp_128_ip.v
// Date: 2026-11-01
// Function: native Block Memory Generator adapter; generated IP is external.
// Parameters: DEPTH=12/24/48/144/288/768; ADDR_W=clog2(DEPTH).
// Clock/reset: common rising edge, no reset, read latency exactly one.
// Generate: scripts/vivado/create_bram_ip.tcl; no fallback to a fake IP.
// Contract: docs/rtl_v2/BRAM_BACKEND.md; bram_sdp_128 checks addresses.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module bram_sdp_128_ip #(
    parameter integer DEPTH = 768,
    parameter integer ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1
) (
    // Both BMG clocks share clk; ports below use the wrapper's word units.
    input  wire                  clk,
    input  wire                  wr_en,
    input  wire [ADDR_W-1:0]     wr_addr,
    input  wire [127:0]          wr_data,
    input  wire [15:0]           wr_strb,
    input  wire                  rd_en,
    input  wire [ADDR_W-1:0]     rd_addr,
    // BMG native DOUTB: no primitive/core output register or extra pipeline.
    output wire [127:0]          rd_data
);
    generate
        if (DEPTH == 12) begin : g_depth_12
            chipds_bram_128x12 u_chipds_bram_128x12 (
                .clka(clk),
                .ena(wr_en),
                .wea(wr_strb),
                .addra(wr_addr),
                .dina(wr_data),
                .clkb(clk),
                .enb(rd_en),
                .addrb(rd_addr),
                .doutb(rd_data)
            );
        end else if (DEPTH == 24) begin : g_depth_24
            chipds_bram_128x24 u_chipds_bram_128x24 (
                .clka(clk),
                .ena(wr_en),
                .wea(wr_strb),
                .addra(wr_addr),
                .dina(wr_data),
                .clkb(clk),
                .enb(rd_en),
                .addrb(rd_addr),
                .doutb(rd_data)
            );
        end else if (DEPTH == 48) begin : g_depth_48
            chipds_bram_128x48 u_chipds_bram_128x48 (
                .clka(clk),
                .ena(wr_en),
                .wea(wr_strb),
                .addra(wr_addr),
                .dina(wr_data),
                .clkb(clk),
                .enb(rd_en),
                .addrb(rd_addr),
                .doutb(rd_data)
            );
        end else if (DEPTH == 144) begin : g_depth_144
            chipds_bram_128x144 u_chipds_bram_128x144 (
                .clka(clk),
                .ena(wr_en),
                .wea(wr_strb),
                .addra(wr_addr),
                .dina(wr_data),
                .clkb(clk),
                .enb(rd_en),
                .addrb(rd_addr),
                .doutb(rd_data)
            );
        end else if (DEPTH == 288) begin : g_depth_288
            chipds_bram_128x288 u_chipds_bram_128x288 (
                .clka(clk),
                .ena(wr_en),
                .wea(wr_strb),
                .addra(wr_addr),
                .dina(wr_data),
                .clkb(clk),
                .enb(rd_en),
                .addrb(rd_addr),
                .doutb(rd_data)
            );
        end else if (DEPTH == 768) begin : g_depth_768
            chipds_bram_128x768 u_chipds_bram_128x768 (
                .clka(clk),
                .ena(wr_en),
                .wea(wr_strb),
                .addra(wr_addr),
                .dina(wr_data),
                .clkb(clk),
                .enb(rd_en),
                .addrb(rd_addr),
                .doutb(rd_data)
            );
        end else begin : g_unsupported
            // Deliberately unresolved: unsupported IP geometry fails elaboration
            // in synthesis as well as simulation instead of returning zeros.
            bram_ip_depth_not_supported u_bram_ip_depth_not_supported ();
        end
    endgenerate
endmodule

`default_nettype wire
