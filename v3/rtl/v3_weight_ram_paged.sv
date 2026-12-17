// =====================================================================
// File: v3/rtl/v3_weight_ram_paged.sv
// EN: Sec 5.2 Paged Weight RAM: splits an 8192 x WIDTH dual-bank RAM into
//     4 independent 2048 x WIDTH physical BRAM pages (8 RAMB36/page = 32 RAMB36/group).
//     Each read/write enables ONLY 1 of 4 pages (64/256 active RAMB36 across all 8 groups,
//     -75% active BRAM switching) with identical 1-cycle sync read latency and 1 MiB capacity.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module v3_weight_ram_paged #(
    parameter integer WIDTH = 128,
    parameter integer K_MAX = 4096,
    parameter integer K_AW = 12,
    parameter integer BANK_BITS = 1,
    parameter integer PAGES = 4
) (
    input  wire                 clk,
    input  wire                 wr_en,
    input  wire [BANK_BITS-1:0] wr_bank,
    input  wire [K_AW-1:0]      wr_addr,
    input  wire [WIDTH-1:0]     wr_data,
    input  wire                 rd_en,
    input  wire [BANK_BITS-1:0] rd_bank,
    input  wire [K_AW-1:0]      rd_addr,
    input  wire                 out_en,
    output wire [WIDTH-1:0]     rd_data
);
    localparam integer ADDR_W = K_AW + BANK_BITS;
    localparam integer PAGE_W = $clog2(PAGES);
    localparam integer SUB_AW = ADDR_W - PAGE_W;
    localparam integer SUB_DEPTH = 1 << SUB_AW;

    wire [ADDR_W-1:0] write_address = {wr_bank, wr_addr};
    wire [ADDR_W-1:0] read_address  = {rd_bank, rd_addr};
    wire [PAGE_W-1:0] wr_page = write_address[ADDR_W-1 -: PAGE_W];
    wire [SUB_AW-1:0] wr_sub  = write_address[SUB_AW-1:0];
    wire [PAGE_W-1:0] rd_page = read_address[ADDR_W-1 -: PAGE_W];
    wire [SUB_AW-1:0] rd_sub  = read_address[SUB_AW-1:0];

    reg  [PAGE_W-1:0] rd_page_q;
    wire [WIDTH-1:0]  page_q [0:PAGES-1];
    wire unused_out_en = out_en;

    always @(posedge clk) begin
        if (rd_en)
            rd_page_q <= rd_page;
    end

    genvar p;
    generate
        for (p = 0; p < PAGES; p = p + 1) begin : g_page
            (* ram_style = "block" *) reg [WIDTH-1:0] mem [0:SUB_DEPTH-1];
            reg [WIDTH-1:0] q;
            always @(posedge clk) begin
                if (wr_en && (wr_page == p[PAGE_W-1:0]))
                    mem[wr_sub] <= wr_data;
                if (rd_en && (rd_page == p[PAGE_W-1:0]))
                    q <= mem[rd_sub];
            end
            assign page_q[p] = q;
        end
    endgenerate

    assign rd_data = page_q[rd_page_q];
endmodule

`default_nettype wire
