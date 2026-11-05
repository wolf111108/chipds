`timescale 1ns/1ps
`default_nettype none

// Fixed parallel composition of 2 overpack_a_dsp_add blocks.
// Fixed 6 BG magnitudes (0..4), two signed INT8 weights, row-major signed11 output.
module dual_3x2_add (
    input  wire clk,
    input  wire rst,
    input  wire ce,
    input  wire in_valid,
    input  wire [17:0] d,
    input  wire [15:0] w,
    input  wire [5:0] token_sign,
    output wire out_valid,
    output wire [131:0] products
);
    wire valid_0;
    overpack_a_dsp_add u_block_0 (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d[8:0]), .w(w),
        .token_sign(token_sign[2:0]),
        .out_valid(valid_0), .products(products[65:0])
    );
    wire valid_1;
    overpack_a_dsp_add u_block_1 (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d[17:9]), .w(w),
        .token_sign(token_sign[5:3]),
        .out_valid(valid_1), .products(products[131:66])
    );
    // All blocks receive identical clock, reset, enable and valid.
    assign out_valid = valid_0;
endmodule

`default_nettype wire
