`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// File: overpack_a_dsp_sub.sv
// Six exact products using layout A; DSP operation M-R.
// ============================================================================
module overpack_a_dsp_sub (
    input  wire          clk,
    input  wire          rst,
    input  wire          ce,
    input  wire          in_valid,
    input  wire [8:0]    d,
    input  wire [15:0]   w,
    input  wire [2:0]    token_sign,
    output reg           out_valid,
    output reg  [65:0]   products
);
    // E1 captures the shared operands. Legal BG magnitudes are 0 through 4.
    // Token signs and valid advance alongside E2 and E3; E4 registers outputs.
    reg [8:0] d_q;
    reg [15:0] w_q;
    reg [2:0] sign_q;
    reg [2:0] sign_m;
    reg [2:0] sign_p;
    reg [2:0] valid_q;

    always @(posedge clk) begin
        if (rst) begin
            d_q       <= 9'd0;
            w_q       <= 16'd0;
            sign_q    <= 3'd0;
            sign_m    <= 3'd0;
            sign_p    <= 3'd0;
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
    wire [2:0] d1 = d_q[5:3];
    wire [2:0] d2 = d_q[8:6];
    wire signed [7:0] w0 = w_q[7:0];
    wire signed [7:0] w1 = w_q[15:8];

    // Recompute only the low seven bits. Each lane keeps its stated subset.
    // Two's-complement signed weights have the same low-bit residues.
    function automatic [6:0] low_product(
        input [2:0] magnitude,
        input [6:0] weight
    );
        begin
            if (magnitude[2]) begin
                low_product = weight << 2;
            end else begin
                low_product = (magnitude[0] ? weight : 7'd0) +
                              (magnitude[1] ? (weight << 1) : 7'd0);
            end
        end
    endfunction

    wire [7:0] weight0_biased = {~w0[7], w0[6:0]};
    // A = d0 + (d1 << 5) + (d2 << 21).
    // B = (w0 + 128) + (w1 << 10).
    wire signed [24:0] packed_a = {1'b0, d2, 13'd0, d1, 2'd0, d0};
    wire signed [17:0] packed_b = {w1, 2'b00, weight0_biased};
    // Row-major field starts: 00=0, 01=10, 10=5, 11=15, 20=21, 21=31.
    // Keep 5 low bits for 01/10/11, and 4 low bits for 20.

    wire [6:0] low_01 = low_product(d0, w1[6:0]);
    wire [4:0] residue_01 = low_01[4:0];
    wire [6:0] low_10 = low_product(d1, weight0_biased[6:0]);
    wire [4:0] residue_10 = low_10[4:0];
    wire [6:0] low_11 = low_product(d1, w1[6:0]);
    wire [4:0] residue_11 = low_11[4:0];
    wire [6:0] low_20 = low_product(d2, weight0_biased[6:0]);
    wire [3:0] residue_20 = low_20[3:0];

    // These shifted residual fields are disjoint, so OR is sufficient.
    wire [47:0] residue_mask =
        ({43'd0, residue_01} << 10) |
        ({43'd0, residue_10} << 5) |
        ({43'd0, residue_11} << 15) |
        ({44'd0, residue_20} << 21);

    wire [47:0] dsp_result;

    // E2 registers M and R inside the DSP; E3 computes P = M - R.
    dse_dsp_multiply_subtract u_dse_dsp_multiply_subtract (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .a(packed_a),
        .b(packed_b),
        .c(residue_mask),
        .p(dsp_result)
    );

    // Negative w1 fields can borrow into later retained fields.
    // Capture these predicates at E2 and align them with P at E3.
    reg borrow_11_m;
    reg borrow_11_p;
    reg borrow_20_m;
    reg borrow_20_p;

    always @(posedge clk) begin
        if (rst) begin
            borrow_11_m <= 1'b0;
            borrow_11_p <= 1'b0;
            borrow_20_m <= 1'b0;
            borrow_20_p <= 1'b0;
        end else if (ce) begin
            borrow_11_m <= w1[7] && (d0 != 3'd0);
            borrow_11_p <= borrow_11_m;
            borrow_20_m <= w1[7] && (d0 != 3'd0 || d1 != 3'd0);
            borrow_20_p <= borrow_20_m;
        end
    end

    // An all-ones retained unsigned field indicates propagated underflow.
    wire borrow_21 = borrow_20_p && (&dsp_result[30:25]);
    wire [4:0] high_11 = dsp_result[24:20] + {4'd0, borrow_11_p};
    wire [5:0] high_20 = dsp_result[30:25] + {5'd0, borrow_20_p};
    wire [9:0] high_21 = dsp_result[40:31] + {9'd0, borrow_21};

    // E2/E3 retain magnitudes for removal of the 128*d weight bias.
    reg [2:0] d0_m;
    reg [2:0] d0_p;
    reg [2:0] d1_m;
    reg [2:0] d1_p;
    reg [2:0] d2_m;
    reg [2:0] d2_p;

    always @(posedge clk) begin
        if (rst) begin
            d0_m <= 3'd0;
            d0_p <= 3'd0;
            d1_m <= 3'd0;
            d1_p <= 3'd0;
            d2_m <= 3'd0;
            d2_p <= 3'd0;
        end else if (ce) begin
            d0_m <= d0;
            d0_p <= d0_m;
            d1_m <= d1;
            d1_p <= d1_m;
            d2_m <= d2;
            d2_p <= d2_m;
        end
    end

    // Keep each low residue until E3, then restore it below the retained high bits.
    reg [4:0] residue_01_m;
    reg [4:0] residue_01_p;
    reg [4:0] residue_10_m;
    reg [4:0] residue_10_p;
    reg [4:0] residue_11_m;
    reg [4:0] residue_11_p;
    reg [3:0] residue_20_m;
    reg [3:0] residue_20_p;

    always @(posedge clk) begin
        if (rst) begin
            residue_01_m <= 5'd0;
            residue_01_p <= 5'd0;
            residue_10_m <= 5'd0;
            residue_10_p <= 5'd0;
            residue_11_m <= 5'd0;
            residue_11_p <= 5'd0;
            residue_20_m <= 4'd0;
            residue_20_p <= 4'd0;
        end else if (ce) begin
            residue_01_m <= residue_01;
            residue_01_p <= residue_01_m;
            residue_10_m <= residue_10;
            residue_10_p <= residue_10_m;
            residue_11_m <= residue_11;
            residue_11_p <= residue_11_m;
            residue_20_m <= residue_20;
            residue_20_p <= residue_20_m;
        end
    end

    wire [9:0] lane_00 = dsp_result[9:0];
    wire [9:0] lane_01 = {dsp_result[19:15], residue_01_p};
    wire [9:0] lane_10 = {dsp_result[14:10], residue_10_p};
    wire [9:0] lane_11 = {high_11, residue_11_p};
    wire [9:0] lane_20 = {high_20, residue_20_p};
    wire [9:0] lane_21 = high_21;

    // Remove the w0 bias, and sign-extend each w1 product.
    wire signed [10:0] product_00_p = {1'b0, lane_00} - {1'b0, d0_p, 7'd0};
    wire signed [10:0] product_01_p = {lane_01[9], lane_01};
    wire signed [10:0] product_10_p = {1'b0, lane_10} - {1'b0, d1_p, 7'd0};
    wire signed [10:0] product_11_p = {lane_11[9], lane_11};
    wire signed [10:0] product_20_p = {1'b0, lane_20} - {1'b0, d2_p, 7'd0};
    wire signed [10:0] product_21_p = {lane_21[9], lane_21};

    // E4 restores each token sign and registers row-major 11-bit products.
    always @(posedge clk) begin
        if (rst) begin
            products <= 66'd0;
        end else if (ce) begin
            products[10:0] <= sign_p[0] ? -product_00_p : product_00_p;
            products[21:11] <= sign_p[0] ? -product_01_p : product_01_p;
            products[32:22] <= sign_p[1] ? -product_10_p : product_10_p;
            products[43:33] <= sign_p[1] ? -product_11_p : product_11_p;
            products[54:44] <= sign_p[2] ? -product_20_p : product_20_p;
            products[65:55] <= sign_p[2] ? -product_21_p : product_21_p;
        end
    end
endmodule

`default_nettype wire
