`timescale 1ns/1ps
`default_nettype none

// One DSP48E1 exact 8x2 overpacking; correction in fabric.
// Fixed 8 BG magnitudes (0..4), two signed INT8 weights, row-major signed11 output.
module overpack_8x2_fabric (
    input  wire clk,
    input  wire rst,
    input  wire ce,
    input  wire in_valid,
    input  wire [23:0] d,
    input  wire [15:0] w,
    input  wire [7:0] token_sign,
    output reg  out_valid,
    output reg  [175:0] products
);

    // E1: operands. E2/E3: datapath. E4: registered signed products.
    // Reset overrides ce; ce=0 freezes every stage, including valid.
    reg [23:0] d_q;
    reg [15:0] w_q;
    reg [7:0] sign_q, sign_m, sign_p;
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
    wire [2:0] d4 = d_q[14:12];
    wire [2:0] d5 = d_q[17:15];
    wire [2:0] d6 = d_q[20:18];
    wire [2:0] d7 = d_q[23:21];
    wire signed [7:0] w0 = w_q[7:0];
    wire signed [7:0] w1 = w_q[15:8];

    // A BG starts: [0, 3, 6, 9, 12, 15, 18, 21]. B weight starts: [0, 10].
    // Sorted fields (row,col): start / recomputed low bits.
    // (0,0): 0 / 0
    // (1,0): 3 / 7
    // (2,0): 6 / 7
    // (3,0): 9 / 7
    // (0,1): 10 / 9
    // (4,0): 12 / 8
    // (1,1): 13 / 9
    // (5,0): 15 / 8
    // (2,1): 16 / 9
    // (6,0): 18 / 8
    // (3,1): 19 / 9
    // (7,0): 21 / 8
    // (4,1): 22 / 9
    // (5,1): 25 / 7
    // (6,1): 28 / 7
    // (7,1): 31 / 7
    wire [7:0] u0 = {~w0[7], w0[6:0]};
    wire signed [17:0] packed_b = {w1, 2'b00, u0};
    // Input BG fields do not overlap; bit24 is zero (positive signed25).
    wire signed [24:0] packed_a =
        ({22'd0, d0} << 0) |
        ({22'd0, d1} << 3) |
        ({22'd0, d2} << 6) |
        ({22'd0, d3} << 9) |
        ({22'd0, d4} << 12) |
        ({22'd0, d5} << 15) |
        ({22'd0, d6} << 18) |
        ({22'd0, d7} << 21);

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
    wire [6:0] residue_10 = low_10[6:0];
    wire [8:0] low_20 = low_product9(d2, {1'b0, u0});
    wire [6:0] residue_20 = low_20[6:0];
    wire [8:0] low_30 = low_product9(d3, {1'b0, u0});
    wire [6:0] residue_30 = low_30[6:0];
    wire [8:0] low_01 = low_product9(d0, {w1[7], w1});
    wire [8:0] residue_01 = low_01[8:0];
    wire [8:0] low_40 = low_product9(d4, {1'b0, u0});
    wire [7:0] residue_40 = low_40[7:0];
    wire [8:0] low_11 = low_product9(d1, {w1[7], w1});
    wire [8:0] residue_11 = low_11[8:0];
    wire [8:0] low_50 = low_product9(d5, {1'b0, u0});
    wire [7:0] residue_50 = low_50[7:0];
    wire [8:0] low_21 = low_product9(d2, {w1[7], w1});
    wire [8:0] residue_21 = low_21[8:0];
    wire [8:0] low_60 = low_product9(d6, {1'b0, u0});
    wire [7:0] residue_60 = low_60[7:0];
    wire [8:0] low_31 = low_product9(d3, {w1[7], w1});
    wire [8:0] residue_31 = low_31[8:0];
    wire [8:0] low_70 = low_product9(d7, {1'b0, u0});
    wire [7:0] residue_70 = low_70[7:0];
    wire [8:0] low_41 = low_product9(d4, {w1[7], w1});
    wire [8:0] residue_41 = low_41[8:0];
    wire [8:0] low_51 = low_product9(d5, {w1[7], w1});
    wire [6:0] residue_51 = low_51[6:0];
    wire [8:0] low_61 = low_product9(d6, {w1[7], w1});
    wire [6:0] residue_61 = low_61[6:0];
    wire [8:0] low_71 = low_product9(d7, {w1[7], w1});
    wire [6:0] residue_71 = low_71[6:0];
    wire [47:0] residue_shift_10 = ({41'd0, residue_10} << 3);
    wire [47:0] residue_shift_20 = ({41'd0, residue_20} << 6);
    wire [47:0] residue_shift_30 = ({41'd0, residue_30} << 9);
    wire [47:0] residue_shift_01 = ({39'd0, residue_01} << 10);
    wire [47:0] residue_shift_40 = ({40'd0, residue_40} << 12);
    wire [47:0] residue_shift_11 = ({39'd0, residue_11} << 13);
    wire [47:0] residue_shift_50 = ({40'd0, residue_50} << 15);
    wire [47:0] residue_shift_21 = ({39'd0, residue_21} << 16);
    wire [47:0] residue_shift_60 = ({40'd0, residue_60} << 18);
    wire [47:0] residue_shift_31 = ({39'd0, residue_31} << 19);
    wire [47:0] residue_shift_70 = ({40'd0, residue_70} << 21);
    wire [47:0] residue_shift_41 = ({39'd0, residue_41} << 22);
    wire [47:0] residue_shift_51 = ({41'd0, residue_51} << 25);
    wire [47:0] residue_shift_61 = ({41'd0, residue_61} << 28);
    wire [47:0] residue_shift_71 = ({41'd0, residue_71} << 31);

    // Residuals overlap: arithmetic addition, never bitwise OR.
    wire [47:0] residue_sum_0_0 = residue_shift_10 + residue_shift_20;
    wire [47:0] residue_sum_0_1 = residue_shift_30 + residue_shift_01;
    wire [47:0] residue_sum_0_2 = residue_shift_40 + residue_shift_11;
    wire [47:0] residue_sum_0_3 = residue_shift_50 + residue_shift_21;
    wire [47:0] residue_sum_0_4 = residue_shift_60 + residue_shift_31;
    wire [47:0] residue_sum_0_5 = residue_shift_70 + residue_shift_41;
    wire [47:0] residue_sum_0_6 = residue_shift_51 + residue_shift_61;
    wire [47:0] residue_sum_1_0 = residue_sum_0_0 + residue_sum_0_1;
    wire [47:0] residue_sum_1_1 = residue_sum_0_2 + residue_sum_0_3;
    wire [47:0] residue_sum_1_2 = residue_sum_0_4 + residue_sum_0_5;
    wire [47:0] residue_sum_1_3 = residue_sum_0_6 + residue_shift_71;
    wire [47:0] residue_sum_2_0 = residue_sum_1_0 + residue_sum_1_1;
    wire [47:0] residue_sum_2_1 = residue_sum_1_2 + residue_sum_1_3;
    wire [47:0] residue_sum_3_0 = residue_sum_2_0 + residue_sum_2_1;
    wire [47:0] residue_sum = residue_sum_3_0;

    // Each negative w1 product adds 2^(field_start+10). These bits are distinct.
    wire negative_01 = w1[7] && (d0 != 3'd0);
    wire negative_11 = w1[7] && (d1 != 3'd0);
    wire negative_21 = w1[7] && (d2 != 3'd0);
    wire negative_31 = w1[7] && (d3 != 3'd0);
    wire negative_41 = w1[7] && (d4 != 3'd0);
    wire negative_51 = w1[7] && (d5 != 3'd0);
    wire negative_61 = w1[7] && (d6 != 3'd0);
    wire negative_71 = w1[7] && (d7 != 3'd0);
    wire [47:0] sign_mask =
        ({47'd0, negative_01} << 20) |
        ({47'd0, negative_11} << 23) |
        ({47'd0, negative_21} << 26) |
        ({47'd0, negative_31} << 29) |
        ({47'd0, negative_41} << 32) |
        ({47'd0, negative_51} << 35) |
        ({47'd0, negative_61} << 38) |
        ({47'd0, negative_71} << 41);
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
    reg [2:0] d4_m, d4_p;
    reg [2:0] d5_m, d5_p;
    reg [2:0] d6_m, d6_p;
    reg [2:0] d7_m, d7_p;
    reg [6:0] residue_10_m, residue_10_p;
    reg [6:0] residue_20_m, residue_20_p;
    reg [6:0] residue_30_m, residue_30_p;
    reg [8:0] residue_01_m, residue_01_p;
    reg [7:0] residue_40_m, residue_40_p;
    reg [8:0] residue_11_m, residue_11_p;
    reg [7:0] residue_50_m, residue_50_p;
    reg [8:0] residue_21_m, residue_21_p;
    reg [7:0] residue_60_m, residue_60_p;
    reg [8:0] residue_31_m, residue_31_p;
    reg [7:0] residue_70_m, residue_70_p;
    reg [8:0] residue_41_m, residue_41_p;
    reg [6:0] residue_51_m, residue_51_p;
    reg [6:0] residue_61_m, residue_61_p;
    reg [6:0] residue_71_m, residue_71_p;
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
            d4_m <= '0;
            d4_p <= '0;
            d5_m <= '0;
            d5_p <= '0;
            d6_m <= '0;
            d6_p <= '0;
            d7_m <= '0;
            d7_p <= '0;
            residue_10_m <= '0;
            residue_10_p <= '0;
            residue_20_m <= '0;
            residue_20_p <= '0;
            residue_30_m <= '0;
            residue_30_p <= '0;
            residue_01_m <= '0;
            residue_01_p <= '0;
            residue_40_m <= '0;
            residue_40_p <= '0;
            residue_11_m <= '0;
            residue_11_p <= '0;
            residue_50_m <= '0;
            residue_50_p <= '0;
            residue_21_m <= '0;
            residue_21_p <= '0;
            residue_60_m <= '0;
            residue_60_p <= '0;
            residue_31_m <= '0;
            residue_31_p <= '0;
            residue_70_m <= '0;
            residue_70_p <= '0;
            residue_41_m <= '0;
            residue_41_p <= '0;
            residue_51_m <= '0;
            residue_51_p <= '0;
            residue_61_m <= '0;
            residue_61_p <= '0;
            residue_71_m <= '0;
            residue_71_p <= '0;
        end else if (ce) begin
            d0_m <= d0;
            d0_p <= d0_m;
            d1_m <= d1;
            d1_p <= d1_m;
            d2_m <= d2;
            d2_p <= d2_m;
            d3_m <= d3;
            d3_p <= d3_m;
            d4_m <= d4;
            d4_p <= d4_m;
            d5_m <= d5;
            d5_p <= d5_m;
            d6_m <= d6;
            d6_p <= d6_m;
            d7_m <= d7;
            d7_p <= d7_m;
            residue_10_m <= residue_10;
            residue_10_p <= residue_10_m;
            residue_20_m <= residue_20;
            residue_20_p <= residue_20_m;
            residue_30_m <= residue_30;
            residue_30_p <= residue_30_m;
            residue_01_m <= residue_01;
            residue_01_p <= residue_01_m;
            residue_40_m <= residue_40;
            residue_40_p <= residue_40_m;
            residue_11_m <= residue_11;
            residue_11_p <= residue_11_m;
            residue_50_m <= residue_50;
            residue_50_p <= residue_50_m;
            residue_21_m <= residue_21;
            residue_21_p <= residue_21_m;
            residue_60_m <= residue_60;
            residue_60_p <= residue_60_m;
            residue_31_m <= residue_31;
            residue_31_p <= residue_31_m;
            residue_70_m <= residue_70;
            residue_70_p <= residue_70_m;
            residue_41_m <= residue_41;
            residue_41_p <= residue_41_m;
            residue_51_m <= residue_51;
            residue_51_p <= residue_51_m;
            residue_61_m <= residue_61;
            residue_61_p <= residue_61_m;
            residue_71_m <= residue_71;
            residue_71_p <= residue_71_m;
        end
    end

    // Each retained high field is disjoint after M+S-R. Restore low residues.
    wire [9:0] lane_00 = clean_product[9:0];
    wire [9:0] lane_10 = {clean_product[12:10], residue_10_p};
    wire [9:0] lane_20 = {clean_product[15:13], residue_20_p};
    wire [9:0] lane_30 = {clean_product[18:16], residue_30_p};
    wire [9:0] lane_01 = {clean_product[19:19], residue_01_p};
    wire [9:0] lane_40 = {clean_product[21:20], residue_40_p};
    wire [9:0] lane_11 = {clean_product[22:22], residue_11_p};
    wire [9:0] lane_50 = {clean_product[24:23], residue_50_p};
    wire [9:0] lane_21 = {clean_product[25:25], residue_21_p};
    wire [9:0] lane_60 = {clean_product[27:26], residue_60_p};
    wire [9:0] lane_31 = {clean_product[28:28], residue_31_p};
    wire [9:0] lane_70 = {clean_product[30:29], residue_70_p};
    wire [9:0] lane_41 = {clean_product[31:31], residue_41_p};
    wire [9:0] lane_51 = {clean_product[34:32], residue_51_p};
    wire [9:0] lane_61 = {clean_product[37:35], residue_61_p};
    wire [9:0] lane_71 = {clean_product[40:38], residue_71_p};
    wire signed [10:0] product_00_p = {1'b0, lane_00} - {1'b0, d0_p, 7'd0};
    wire signed [10:0] product_01_p = {lane_01[9], lane_01};
    wire signed [10:0] product_10_p = {1'b0, lane_10} - {1'b0, d1_p, 7'd0};
    wire signed [10:0] product_11_p = {lane_11[9], lane_11};
    wire signed [10:0] product_20_p = {1'b0, lane_20} - {1'b0, d2_p, 7'd0};
    wire signed [10:0] product_21_p = {lane_21[9], lane_21};
    wire signed [10:0] product_30_p = {1'b0, lane_30} - {1'b0, d3_p, 7'd0};
    wire signed [10:0] product_31_p = {lane_31[9], lane_31};
    wire signed [10:0] product_40_p = {1'b0, lane_40} - {1'b0, d4_p, 7'd0};
    wire signed [10:0] product_41_p = {lane_41[9], lane_41};
    wire signed [10:0] product_50_p = {1'b0, lane_50} - {1'b0, d5_p, 7'd0};
    wire signed [10:0] product_51_p = {lane_51[9], lane_51};
    wire signed [10:0] product_60_p = {1'b0, lane_60} - {1'b0, d6_p, 7'd0};
    wire signed [10:0] product_61_p = {lane_61[9], lane_61};
    wire signed [10:0] product_70_p = {1'b0, lane_70} - {1'b0, d7_p, 7'd0};
    wire signed [10:0] product_71_p = {lane_71[9], lane_71};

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
            products[98:88] <= sign_p[4] ? -product_40_p : product_40_p;
            products[109:99] <= sign_p[4] ? -product_41_p : product_41_p;
            products[120:110] <= sign_p[5] ? -product_50_p : product_50_p;
            products[131:121] <= sign_p[5] ? -product_51_p : product_51_p;
            products[142:132] <= sign_p[6] ? -product_60_p : product_60_p;
            products[153:143] <= sign_p[6] ? -product_61_p : product_61_p;
            products[164:154] <= sign_p[7] ? -product_70_p : product_70_p;
            products[175:165] <= sign_p[7] ? -product_71_p : product_71_p;
        end
    end
endmodule

`default_nettype wire
