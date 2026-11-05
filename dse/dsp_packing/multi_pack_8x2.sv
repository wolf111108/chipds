`timescale 1ns/1ps
`default_nettype none

// Fixed parallel composition of 4 pack_2x2 blocks.
// Fixed 8 BG magnitudes (0..4), two signed INT8 weights, row-major signed11 output.
module multi_pack_8x2 (
    input  wire clk,
    input  wire rst,
    input  wire ce,
    input  wire in_valid,
    input  wire [23:0] d,
    input  wire [15:0] w,
    input  wire [7:0] token_sign,
    output wire out_valid,
    output wire [175:0] products
);
    wire valid_0;
    pack_2x2 u_block_0 (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d[5:0]), .w(w),
        .token_sign(token_sign[1:0]),
        .out_valid(valid_0), .products(products[43:0])
    );
    wire valid_1;
    pack_2x2 u_block_1 (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d[11:6]), .w(w),
        .token_sign(token_sign[3:2]),
        .out_valid(valid_1), .products(products[87:44])
    );
    wire valid_2;
    pack_2x2 u_block_2 (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d[17:12]), .w(w),
        .token_sign(token_sign[5:4]),
        .out_valid(valid_2), .products(products[131:88])
    );
    wire valid_3;
    pack_2x2 u_block_3 (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d[23:18]), .w(w),
        .token_sign(token_sign[7:6]),
        .out_valid(valid_3), .products(products[175:132])
    );
    // All blocks receive identical clock, reset, enable and valid.
    assign out_valid = valid_0;
endmodule

`default_nettype wire
