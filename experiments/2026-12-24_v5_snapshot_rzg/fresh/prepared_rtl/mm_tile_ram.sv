// =====================================================================
// File / 文件: mm_tile_ram.sv
// Author: wolf111108 | Contact / 联系: github.com/wolf111108/chipds/issues
// Revision / 版本: 1.0 | Date / 日期: 2026-11-23
// EN: Two logical tile banks in one synchronous simple dual-port RAM.
// CN: 一写一读同步 SRAM，最高地址位选择乒乓 bank。
// Parameters / 参数: WIDTH >= 1 (64), K_MAX >= 1 (64);
// K_AW = max(1, ceil(log2(K_MAX))) is the per-bank K address width.
// K_AW 为 bank 内 K 地址位宽。每个 bank 仅 0..K_MAX-1 为有效地址。
// Clock / 时钟: rising edge / 上升沿。No reset / 数据无需复位。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module mm_tile_ram #(
    parameter integer WIDTH = 64,
    parameter integer K_MAX = 64,
    parameter integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1,
    parameter integer BANK_BITS = 1,
    parameter bit OUT_REG = 0
) (
    input  wire                 clk,        // Common write/read edge.
    input  wire                 wr_en,      // One full word on each high edge.
    input  wire [BANK_BITS-1:0] wr_bank,    // Host-owned bank.
    input  wire [K_AW-1:0]      wr_addr,    // K index in the selected bank.
    input  wire [WIDTH-1:0]     wr_data,    // Full word, lane 0 at LSB.
    input  wire                 rd_en,      // Sample read address when high.
    input  wire [BANK_BITS-1:0] rd_bank,    // Compute-owned bank.
    input  wire [K_AW-1:0]      rd_addr,    // K index in the selected bank.
    input  wire                 out_en,     // Advance optional output register.
    output wire [WIDTH-1:0]     rd_data     // Registered; holds when disabled.
);
    // Keep the original two-bank mapping for legacy implementations.
    // Resident slots interleave within a K row so a non-power-of-two K
    // leaves no unused stride between resident tiles.
    localparam integer DEPTH = BANK_BITS == 1 ? (1 << K_AW) + K_MAX
                                              : K_MAX * (1 << BANK_BITS);
    wire [K_AW+BANK_BITS-1:0] write_address = BANK_BITS == 1 ?
        {wr_bank, wr_addr} : {wr_addr, wr_bank};
    wire [K_AW+BANK_BITS-1:0] read_address = BANK_BITS == 1 ?
        {rd_bank, rd_addr} : {rd_addr, rd_bank};
    (* ram_style = "block" *) reg [WIDTH-1:0] memory [0:DEPTH-1];
    reg [WIDTH-1:0] mem_q;

    always @(posedge clk) begin
        if (wr_en)
            memory[write_address] <= wr_data;
        if (rd_en)
            mem_q <= memory[read_address];
    end

    generate
        if (OUT_REG) begin : g_out_reg
            reg [WIDTH-1:0] out_q;
            always @(posedge clk) begin
                if (out_en)
                    out_q <= mem_q;
            end
            assign rd_data = out_q;
        end else begin : g_direct_out
            wire unused_out_en = out_en;
            assign rd_data = mem_q;
        end
    endgenerate
endmodule

`default_nettype wire
