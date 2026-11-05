`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// File: hybrid_3x2.sv
// A 2x2 DSP pack for rows 0/1, plus two complete soft products for row 2.
// ============================================================================
module hybrid_3x2 (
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

    // Offset w0 from signed INT8 to unsigned 0..255 by flipping its sign bit.
    wire [7:0] weight0_biased = {~w0[7], w0[6:0]};
    // A = d0 + (d1 << 20); B = (w0 + 128) + (w1 << 10).
    // The four 10-bit fields begin at bits 0, 10, 20 and 30.
    wire signed [24:0] packed_a = {2'b00, d1, 17'd0, d0};
    wire signed [17:0] packed_b = {w1, 2'b00, weight0_biased};
    wire [47:0] dsp_result;

    dse_dsp_multiply u_dse_dsp_multiply (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .a(packed_a),
        .b(packed_b),
        .p(dsp_result)
    );

    // E2/E3 retain magnitudes for removal of the 128*d weight bias.
    reg [2:0] d0_m;
    reg [2:0] d0_p;
    reg [2:0] d1_m;
    reg [2:0] d1_p;

    always @(posedge clk) begin
        if (rst) begin
            d0_m <= 3'd0;
            d0_p <= 3'd0;
            d1_m <= 3'd0;
            d1_p <= 3'd0;
        end else if (ce) begin
            d0_m <= d0;
            d0_p <= d0_m;
            d1_m <= d1;
            d1_p <= d1_m;
        end
    end

    // The signed d0*w1 field can borrow from the upper pair of fields.
    wire signed [9:0] lane_01 = dsp_result[19:10];
    wire [19:0] upper_fields = dsp_result[39:20] + {19'd0, lane_01[9]};
    wire signed [10:0] product_00_p = {1'b0, dsp_result[9:0]} - {1'b0, d0_p, 7'd0};
    wire signed [10:0] product_01_p = {lane_01[9], lane_01};
    wire signed [10:0] product_10_p = {1'b0, upper_fields[9:0]} - {1'b0, d1_p, 7'd0};
    wire signed [10:0] product_11_p = {upper_fields[19], upper_fields[19:10]};

    // E2 computes each complete soft product. E3 aligns with the DSP path.
    (* use_dsp = "no" *) reg signed [10:0] product_20_m;
    (* use_dsp = "no" *) reg signed [10:0] product_20_p;
    (* use_dsp = "no" *) reg signed [10:0] product_21_m;
    (* use_dsp = "no" *) reg signed [10:0] product_21_p;

    always @(posedge clk) begin
        if (rst) begin
            product_20_m <= 11'sd0;
            product_20_p <= 11'sd0;
            product_21_m <= 11'sd0;
            product_21_p <= 11'sd0;
        end else if (ce) begin
            product_20_m <= soft_product(d2, w0);
            product_20_p <= product_20_m;
            product_21_m <= soft_product(d2, w1);
            product_21_p <= product_21_m;
        end
    end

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
