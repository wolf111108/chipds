`timescale 1ns/1ps
`default_nettype none

// Complete soft PE reference; no DSP blocks.
// Fixed 8 BG magnitudes (0..4), two signed INT8 weights, row-major signed11 output.
module soft_8x2 (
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


    (* use_dsp = "no" *) reg [10:0] product_00_m, product_00_p;
    (* use_dsp = "no" *) reg [10:0] product_01_m, product_01_p;
    (* use_dsp = "no" *) reg [10:0] product_10_m, product_10_p;
    (* use_dsp = "no" *) reg [10:0] product_11_m, product_11_p;
    (* use_dsp = "no" *) reg [10:0] product_20_m, product_20_p;
    (* use_dsp = "no" *) reg [10:0] product_21_m, product_21_p;
    (* use_dsp = "no" *) reg [10:0] product_30_m, product_30_p;
    (* use_dsp = "no" *) reg [10:0] product_31_m, product_31_p;
    (* use_dsp = "no" *) reg [10:0] product_40_m, product_40_p;
    (* use_dsp = "no" *) reg [10:0] product_41_m, product_41_p;
    (* use_dsp = "no" *) reg [10:0] product_50_m, product_50_p;
    (* use_dsp = "no" *) reg [10:0] product_51_m, product_51_p;
    (* use_dsp = "no" *) reg [10:0] product_60_m, product_60_p;
    (* use_dsp = "no" *) reg [10:0] product_61_m, product_61_p;
    (* use_dsp = "no" *) reg [10:0] product_70_m, product_70_p;
    (* use_dsp = "no" *) reg [10:0] product_71_m, product_71_p;
    always @(posedge clk) begin
        if (rst) begin
            product_00_m <= '0;
            product_00_p <= '0;
            product_01_m <= '0;
            product_01_p <= '0;
            product_10_m <= '0;
            product_10_p <= '0;
            product_11_m <= '0;
            product_11_p <= '0;
            product_20_m <= '0;
            product_20_p <= '0;
            product_21_m <= '0;
            product_21_p <= '0;
            product_30_m <= '0;
            product_30_p <= '0;
            product_31_m <= '0;
            product_31_p <= '0;
            product_40_m <= '0;
            product_40_p <= '0;
            product_41_m <= '0;
            product_41_p <= '0;
            product_50_m <= '0;
            product_50_p <= '0;
            product_51_m <= '0;
            product_51_p <= '0;
            product_60_m <= '0;
            product_60_p <= '0;
            product_61_m <= '0;
            product_61_p <= '0;
            product_70_m <= '0;
            product_70_p <= '0;
            product_71_m <= '0;
            product_71_p <= '0;
        end else if (ce) begin
            product_00_m <= soft_product(d0, w0);
            product_00_p <= product_00_m;
            product_01_m <= soft_product(d0, w1);
            product_01_p <= product_01_m;
            product_10_m <= soft_product(d1, w0);
            product_10_p <= product_10_m;
            product_11_m <= soft_product(d1, w1);
            product_11_p <= product_11_m;
            product_20_m <= soft_product(d2, w0);
            product_20_p <= product_20_m;
            product_21_m <= soft_product(d2, w1);
            product_21_p <= product_21_m;
            product_30_m <= soft_product(d3, w0);
            product_30_p <= product_30_m;
            product_31_m <= soft_product(d3, w1);
            product_31_p <= product_31_m;
            product_40_m <= soft_product(d4, w0);
            product_40_p <= product_40_m;
            product_41_m <= soft_product(d4, w1);
            product_41_p <= product_41_m;
            product_50_m <= soft_product(d5, w0);
            product_50_p <= product_50_m;
            product_51_m <= soft_product(d5, w1);
            product_51_p <= product_51_m;
            product_60_m <= soft_product(d6, w0);
            product_60_p <= product_60_m;
            product_61_m <= soft_product(d6, w1);
            product_61_p <= product_61_m;
            product_70_m <= soft_product(d7, w0);
            product_70_p <= product_70_m;
            product_71_m <= soft_product(d7, w1);
            product_71_p <= product_71_m;
        end
    end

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
