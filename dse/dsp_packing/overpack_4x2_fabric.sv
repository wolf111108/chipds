`timescale 1ns/1ps
`default_nettype none

// One DSP48E1 exact 4x2 overpacking; correction in fabric.
// Fixed 4 BG magnitudes (0..4), two signed INT8 weights, row-major signed11 output.
module overpack_4x2_fabric (
    input  wire clk,
    input  wire rst,
    input  wire ce,
    input  wire in_valid,
    input  wire [11:0] d,
    input  wire [15:0] w,
    input  wire [3:0] token_sign,
    output reg  out_valid,
    output reg  [87:0] products
);

    // E1: operands. E2/E3: datapath. E4: registered signed products.
    // Reset overrides ce; ce=0 freezes every stage, including valid.
    reg [11:0] d_q;
    reg [15:0] w_q;
    reg [3:0] sign_q, sign_m, sign_p;
    reg [2:0] valid_q;
    always @(posedge clk) begin
        if (rst) begin
            d_q <= '0;
            w_q <= '0;
            sign_q <= '0;
            sign_m <= '0;
            sign_p <= '0;
            valid_q <= '0;
            out_valid <= 1'b0;
        end else if (ce) begin
            d_q <= d;
            w_q <= w;
            sign_q <= token_sign;
            sign_m <= sign_q;
            sign_p <= sign_m;
            valid_q <= {valid_q[1:0], in_valid};
            out_valid <= valid_q[2];
        end
    end
    wire [2:0] d0 = d_q[2:0];
    wire [2:0] d1 = d_q[5:3];
    wire [2:0] d2 = d_q[8:6];
    wire [2:0] d3 = d_q[11:9];
    wire signed [7:0] w0 = w_q[7:0];
    wire signed [7:0] w1 = w_q[15:8];

    // A BG starts: [0, 4, 17, 21]. B weight starts: [0, 10].
    // Sorted fields (row,col): start / recomputed low bits.
    // (0,0): 0 / 0
    // (1,0): 4 / 6
    // (0,1): 10 / 4
    // (1,1): 14 / 6
    // (2,0): 17 / 7
    // (3,0): 21 / 6
    // (2,1): 27 / 4
    // (3,1): 31 / 6
    wire [7:0] u0 = {~w0[7], w0[6:0]};
    wire signed [17:0] packed_b = {w1, 2'b00, u0};
    // Input BG fields do not overlap; bit24 is zero (positive signed25).
    wire signed [24:0] packed_a =
        ({22'd0, d0} << 0) |
        ({22'd0, d1} << 4) |
        ({22'd0, d2} << 17) |
        ({22'd0, d3} << 21);

    // All residues use modulo512 arithmetic, then take the stated low bits.
    // Signed w1 MUST be sign-extended: a 9-bit residue can see weight bit8.
    function automatic [8:0] low_product9(
        input [2:0] magnitude,
        input [8:0] weight
    );
        begin
            if (magnitude[2])
                low_product9 = weight << 2;
            else
                low_product9 = (magnitude[0] ? weight : 9'd0) +
                               (magnitude[1] ? (weight << 1) : 9'd0);
        end
    endfunction
    wire [8:0] low_10 = low_product9(d1, {1'b0, u0});
    wire [5:0] residue_10 = low_10[5:0];
    wire [8:0] low_01 = low_product9(d0, {w1[7], w1});
    wire [3:0] residue_01 = low_01[3:0];
    wire [8:0] low_11 = low_product9(d1, {w1[7], w1});
    wire [5:0] residue_11 = low_11[5:0];
    wire [8:0] low_20 = low_product9(d2, {1'b0, u0});
    wire [6:0] residue_20 = low_20[6:0];
    wire [8:0] low_30 = low_product9(d3, {1'b0, u0});
    wire [5:0] residue_30 = low_30[5:0];
    wire [8:0] low_21 = low_product9(d2, {w1[7], w1});
    wire [3:0] residue_21 = low_21[3:0];
    wire [8:0] low_31 = low_product9(d3, {w1[7], w1});
    wire [5:0] residue_31 = low_31[5:0];
    wire [47:0] residue_shift_10 = ({42'd0, residue_10} << 4);
    wire [47:0] residue_shift_01 = ({44'd0, residue_01} << 10);
    wire [47:0] residue_shift_11 = ({42'd0, residue_11} << 14);
    wire [47:0] residue_shift_20 = ({41'd0, residue_20} << 17);
    wire [47:0] residue_shift_30 = ({42'd0, residue_30} << 21);
    wire [47:0] residue_shift_21 = ({44'd0, residue_21} << 27);
    wire [47:0] residue_shift_31 = ({42'd0, residue_31} << 31);

    // Residuals overlap: arithmetic addition, never bitwise OR.
    wire [47:0] residue_sum_0_0 = residue_shift_10 + residue_shift_01;
    wire [47:0] residue_sum_0_1 = residue_shift_11 + residue_shift_20;
    wire [47:0] residue_sum_0_2 = residue_shift_30 + residue_shift_21;
    wire [47:0] residue_sum_1_0 = residue_sum_0_0 + residue_sum_0_1;
    wire [47:0] residue_sum_1_1 = residue_sum_0_2 + residue_shift_31;
    wire [47:0] residue_sum_2_0 = residue_sum_1_0 + residue_sum_1_1;
    wire [47:0] residue_sum = residue_sum_2_0;

    // Each negative w1 product adds 2^(field_start+10). These bits are distinct.
    wire negative_01 = w1[7] && (d0 != 3'd0);
    wire negative_11 = w1[7] && (d1 != 3'd0);
    wire negative_21 = w1[7] && (d2 != 3'd0);
    wire negative_31 = w1[7] && (d3 != 3'd0);
    wire [47:0] sign_mask =
        ({47'd0, negative_01} << 20) |
        ({47'd0, negative_11} << 24) |
        ({47'd0, negative_21} << 37) |
        ({47'd0, negative_31} << 41);
    wire [47:0] correction = sign_mask - residue_sum;

    // E2/E3 DSP multiply; the final M+(S-R) addition remains in fabric.
    wire [47:0] dsp_result;
    dse_dsp_multiply u_dsp (
        .clk(clk), .rst(rst), .ce(ce),
        .a(packed_a), .b(packed_b), .p(dsp_result)
    );

    reg [47:0] correction_m, correction_p;
    always @(posedge clk) begin
        if (rst) begin
            correction_m <= '0;
            correction_p <= '0;
        end else if (ce) begin
            correction_m <= correction;
            correction_p <= correction_m;
        end
    end
    wire [47:0] clean_product = dsp_result + correction_p;

    reg [2:0] d0_m, d0_p;
    reg [2:0] d1_m, d1_p;
    reg [2:0] d2_m, d2_p;
    reg [2:0] d3_m, d3_p;
    reg [5:0] residue_10_m, residue_10_p;
    reg [3:0] residue_01_m, residue_01_p;
    reg [5:0] residue_11_m, residue_11_p;
    reg [6:0] residue_20_m, residue_20_p;
    reg [5:0] residue_30_m, residue_30_p;
    reg [3:0] residue_21_m, residue_21_p;
    reg [5:0] residue_31_m, residue_31_p;
    always @(posedge clk) begin
        if (rst) begin
            d0_m <= '0;
            d0_p <= '0;
            d1_m <= '0;
            d1_p <= '0;
            d2_m <= '0;
            d2_p <= '0;
            d3_m <= '0;
            d3_p <= '0;
            residue_10_m <= '0;
            residue_10_p <= '0;
            residue_01_m <= '0;
            residue_01_p <= '0;
            residue_11_m <= '0;
            residue_11_p <= '0;
            residue_20_m <= '0;
            residue_20_p <= '0;
            residue_30_m <= '0;
            residue_30_p <= '0;
            residue_21_m <= '0;
            residue_21_p <= '0;
            residue_31_m <= '0;
            residue_31_p <= '0;
        end else if (ce) begin
            d0_m <= d0;
            d0_p <= d0_m;
            d1_m <= d1;
            d1_p <= d1_m;
            d2_m <= d2;
            d2_p <= d2_m;
            d3_m <= d3;
            d3_p <= d3_m;
            residue_10_m <= residue_10;
            residue_10_p <= residue_10_m;
            residue_01_m <= residue_01;
            residue_01_p <= residue_01_m;
            residue_11_m <= residue_11;
            residue_11_p <= residue_11_m;
            residue_20_m <= residue_20;
            residue_20_p <= residue_20_m;
            residue_30_m <= residue_30;
            residue_30_p <= residue_30_m;
            residue_21_m <= residue_21;
            residue_21_p <= residue_21_m;
            residue_31_m <= residue_31;
            residue_31_p <= residue_31_m;
        end
    end

    // Each retained high field is disjoint after M+S-R. Restore low residues.
    wire [9:0] lane_00 = clean_product[9:0];
    wire [9:0] lane_10 = {clean_product[13:10], residue_10_p};
    wire [9:0] lane_01 = {clean_product[19:14], residue_01_p};
    wire [9:0] lane_11 = {clean_product[23:20], residue_11_p};
    wire [9:0] lane_20 = {clean_product[26:24], residue_20_p};
    wire [9:0] lane_30 = {clean_product[30:27], residue_30_p};
    wire [9:0] lane_21 = {clean_product[36:31], residue_21_p};
    wire [9:0] lane_31 = {clean_product[40:37], residue_31_p};
    wire signed [10:0] product_00_p = {1'b0, lane_00} - {1'b0, d0_p, 7'd0};
    wire signed [10:0] product_01_p = {lane_01[9], lane_01};
    wire signed [10:0] product_10_p = {1'b0, lane_10} - {1'b0, d1_p, 7'd0};
    wire signed [10:0] product_11_p = {lane_11[9], lane_11};
    wire signed [10:0] product_20_p = {1'b0, lane_20} - {1'b0, d2_p, 7'd0};
    wire signed [10:0] product_21_p = {lane_21[9], lane_21};
    wire signed [10:0] product_30_p = {1'b0, lane_30} - {1'b0, d3_p, 7'd0};
    wire signed [10:0] product_31_p = {lane_31[9], lane_31};

    // E4: restore token sign after weight bias/sign recovery.
    always @(posedge clk) begin
        if (rst) begin
            products <= '0;
        end else if (ce) begin
            products[10:0] <= sign_p[0] ? -product_00_p : product_00_p;
            products[21:11] <= sign_p[0] ? -product_01_p : product_01_p;
            products[32:22] <= sign_p[1] ? -product_10_p : product_10_p;
            products[43:33] <= sign_p[1] ? -product_11_p : product_11_p;
            products[54:44] <= sign_p[2] ? -product_20_p : product_20_p;
            products[65:55] <= sign_p[2] ? -product_21_p : product_21_p;
            products[76:66] <= sign_p[3] ? -product_30_p : product_30_p;
            products[87:77] <= sign_p[3] ? -product_31_p : product_31_p;
        end
    end
endmodule

`default_nettype wire
