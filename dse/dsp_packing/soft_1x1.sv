`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// File: soft_1x1.sv
// 1 complete soft products per enabled cycle; zero DSP48E1 blocks.
// ============================================================================
module soft_1x1 (
    input  wire          clk,
    input  wire          rst,
    input  wire          ce,
    input  wire          in_valid,
    input  wire [2:0]    d,
    input  wire [7:0]    w,
    input  wire [0:0]    token_sign,
    output reg           out_valid,
    output reg  [10:0]   products
);
    // E1 captures the shared operands. Legal BG magnitudes are 0 through 4.
    // Token signs and valid advance alongside E2 and E3; E4 registers outputs.
    reg [2:0] d_q;
    reg [7:0] w_q;
    reg [0:0] sign_q;
    reg [0:0] sign_m;
    reg [0:0] sign_p;
    reg [2:0] valid_q;

    always @(posedge clk) begin
        if (rst) begin
            d_q       <= 3'd0;
            w_q       <= 8'd0;
            sign_q    <= 1'd0;
            sign_m    <= 1'd0;
            sign_p    <= 1'd0;
            valid_q   <= 3'd0;
            out_valid <= 1'b0;
        end else if (ce) begin
            d_q       <= d;
            w_q       <= w;
            sign_q    <= token_sign;
            sign_m    <= sign_q;
            sign_p    <= sign_m;
            valid_q   <= {valid_q[1:0], in_valid};
            out_valid <= valid_q[2];
        end
    end

    wire [2:0] d0 = d_q[2:0];
    wire signed [7:0] w0 = w_q[7:0];

    // A fixed 3-by-8 operation using only selection, shifts and addition.
    // Bit 2 denotes magnitude 4. The input contract excludes magnitudes 5..7.
    function automatic signed [10:0] soft_product(
        input [2:0] magnitude,
        input signed [7:0] weight
    );
        reg signed [10:0] extended_weight;
        begin
            extended_weight = {{3{weight[7]}}, weight};
            if (magnitude[2]) begin
                soft_product = extended_weight <<< 2;
            end else begin
                soft_product = (magnitude[0] ? extended_weight : 11'sd0) +
                               (magnitude[1] ? (extended_weight <<< 1) : 11'sd0);
            end
        end
    endfunction

    // E2 computes each complete soft product. E3 aligns with the DSP path.
    (* use_dsp = "no" *) reg signed [10:0] product_00_m;
    (* use_dsp = "no" *) reg signed [10:0] product_00_p;

    always @(posedge clk) begin
        if (rst) begin
            product_00_m <= 11'sd0;
            product_00_p <= 11'sd0;
        end else if (ce) begin
            product_00_m <= soft_product(d0, w0);
            product_00_p <= product_00_m;
        end
    end

    // E4 restores each token sign and registers row-major 11-bit products.
    always @(posedge clk) begin
        if (rst) begin
            products <= 11'd0;
        end else if (ce) begin
            products[10:0] <= sign_p[0] ? -product_00_p : product_00_p;
        end
    end
endmodule

`default_nettype wire
