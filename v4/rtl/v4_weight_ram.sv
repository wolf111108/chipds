// One W4 stripe. {ping/pong, row[11:0]} selects one of four 2K pages.
// One synchronous read and one independent write. The host must not read
// and write the same word concurrently, as in the original ping/pong RAM.
`timescale 1ns/1ps
`default_nettype none
module v4_weight_ram #(
    parameter integer WIDTH = 128
) (
    input  wire             clk,
    input  wire             wr_en,
    input  wire [12:0]      wr_row,
    input  wire [WIDTH-1:0] wr_data,
    input  wire             rd_en,
    input  wire [12:0]      rd_row,
    output wire [WIDTH-1:0] rd_data
);
    wire [3:0] page_wr_en = wr_en ? (4'b0001 << wr_row[12:11]) : 4'b0;
    wire [3:0] page_rd_en = rd_en ? (4'b0001 << rd_row[12:11]) : 4'b0;
    wire [WIDTH-1:0] page_data [0:3];
    reg [1:0] rd_page_q;
    // Keep the page tag aligned with the synchronous data, including bubbles.
    always @(posedge clk)
        if (rd_en)
            rd_page_q <= rd_row[12:11];

    for (genvar page = 0; page < 4; page = page + 1) begin : g_page
        (* ram_style = "block" *) reg [WIDTH-1:0] mem [0:2047];
        reg [WIDTH-1:0] data_q;
        always @(posedge clk) begin
            if (page_wr_en[page])
                mem[wr_row[10:0]] <= wr_data;
            if (page_rd_en[page])
                data_q <= mem[rd_row[10:0]];
        end
        assign page_data[page] = data_q;
    end
    assign rd_data = page_data[rd_page_q];
endmodule
`default_nettype wire
