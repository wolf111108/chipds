// Two 1024-row banks, two independently enabled 512-row pages per bank.
// The V4.1 frontend still presents {bank,12-bit offset}. Only 0..1023 are legal.
`timescale 1ns/1ps
module v5_weight_ram #(parameter integer WIDTH=64) (
    input wire clk, wr_en, rd_en,
    input wire [12:0] wr_row, rd_row,
    input wire [WIDTH-1:0] wr_data,
    output wire [WIDTH-1:0] rd_data
);
    wire [1:0] wp = {wr_row[12],wr_row[9]};
    wire [1:0] rp = {rd_row[12],rd_row[9]};
    reg [1:0] selected;
    always @(posedge clk) if (rd_en) selected <= rp;
    wire [WIDTH-1:0] data [0:3];
    for (genvar p=0;p<4;p=p+1) begin: page
        (* ram_style="block" *) reg [WIDTH-1:0] mem[0:511];
        reg [WIDTH-1:0] q;
        always @(posedge clk) begin
            if (wr_en && wp==p) mem[wr_row[8:0]] <= wr_data;
            if (rd_en && rp==p) q <= mem[rd_row[8:0]];
        end
        assign data[p] = q;
    end
    assign rd_data = data[selected];
`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (wr_en && |wr_row[11:10]) $fatal(1,"B write out of range");
        if (rd_en && |rd_row[11:10]) $fatal(1,"B read out of range");
        if (rd_en && wr_en && rd_row==wr_row) $fatal(1,"B address collision");
    end
`endif
endmodule
