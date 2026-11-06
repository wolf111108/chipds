`timescale 1ns/1ps
`default_nettype none

// Two exact 4x2 add-corrected packing blocks: 16 products/cycle, two DSPs.
// The two weights are shared; the eight BGs remain independent.
module dual_4x2_add (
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
    wire valid_1;
    overpack_4x2_dsp_add u_block_0 (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d[11:0]), .w(w), .token_sign(token_sign[3:0]),
        .out_valid(valid_0), .products(products[87:0])
    );
    overpack_4x2_dsp_add u_block_1 (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d[23:12]), .w(w), .token_sign(token_sign[7:4]),
        .out_valid(valid_1), .products(products[175:88])
    );
    // Both children receive the same valid/reset/enable and have equal latency.
    assign out_valid = valid_0;
endmodule

`default_nettype wire
