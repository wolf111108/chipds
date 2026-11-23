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
    parameter integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1
) (
    input  wire                 clk,        // Common write/read edge.
    input  wire                 wr_en,      // One full word on each high edge.
    input  wire                 wr_bank,    // Host-owned bank.
    input  wire [K_AW-1:0]      wr_addr,    // K index in the selected bank.
    input  wire [WIDTH-1:0]     wr_data,    // Full word, lane 0 at LSB.
    input  wire                 rd_en,      // Sample read address when high.
    input  wire                 rd_bank,    // Compute-owned bank.
    input  wire [K_AW-1:0]      rd_addr,    // K index in the selected bank.
    output reg  [WIDTH-1:0]     rd_data     // Registered; holds when rd_en=0.
);
    // The padded bank stride keeps address selection to wiring, including
    // non-power-of-two tile depths. The host owns collision avoidance.
    localparam integer BANK_STRIDE = 1 << K_AW;
    wire [K_AW:0] write_address = {wr_bank, wr_addr};
    wire [K_AW:0] read_address = {rd_bank, rd_addr};
    // Vivado block RAM inference hint. Functional simulation uses this array.
    (* ram_style = "block" *) reg [WIDTH-1:0] memory [0:BANK_STRIDE+K_MAX-1];

    always @(posedge clk) begin
        if (wr_en)
            memory[write_address] <= wr_data;
        if (rd_en)
            rd_data <= memory[read_address];
    end
endmodule

`default_nettype wire
