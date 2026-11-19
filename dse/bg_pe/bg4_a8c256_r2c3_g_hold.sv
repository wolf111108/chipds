`timescale 1ns/1ps
`default_nettype none

// W4 products-only experiment C. The shared hold mux is before broadcast and
// signed-weight normalization. Its cost is included in the routed top.
module bg4_a8c256_r2c3_g_hold (
    input wire clk, rst, ce, in_valid,
    input wire [23:0] d,
    input wire [7:0] token_sign,
    input wire [1023:0] w,
    input wire [255:0] w_signed,
    output wire out_valid,
    output wire [14335:0] products
);
    wire read_weight = ce && (|d);
    reg [1023:0] last_w;
    reg [255:0] last_signed;
    always @(posedge clk) begin
        if (rst) begin
            last_w <= '0;
            last_signed <= '0;
        end else if (read_weight) begin
            last_w <= w;
            last_signed <= w_signed;
        end
    end

    // Feed through on an active group to preserve the original input latency.
    (* keep = "true" *) wire [1023:0] broadcast_w = read_weight ? w : last_w;
    wire [255:0] broadcast_signed = read_weight ? w_signed : last_signed;
    bg4_a8c256_r2c3_g array (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d), .token_sign(token_sign), .w(broadcast_w), .w_signed(broadcast_signed),
        .out_valid(out_valid), .products(products)
    );
endmodule

`default_nettype wire
