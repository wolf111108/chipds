// ============================================================================
// File: v2_pe_cluster.sv                   Author: wolf111108
// Contact: github.com/wolf111108/chipds/issues; 2026-11-23; revision: git log.
// EN: One 2-row cluster, NC=1..3 columns (default 3). E1 normalizes INT4,
//     E2/E3 multiply, E4 restores sign, E5 aligns each term, E6 updates ACC32.
// 中文：每簇 2 行、1～3 列。E1 取幅值，E2/E3 乘法，E4 恢复符号，E5 按位权对齐，
//     E6 累加。控制使用同步复位，寄存的数据只在有效拍使用。
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module v2_pe_cluster #(
    parameter integer NC = 3,
    parameter bit ACC_CLEAR_INCLUDES_RST = 1'b0
) (
    input  wire                   clk,       // Rising edge.
    input  wire                   rst,       // Synchronous clear/flush.
    input  wire                   acc_clear, // Clear between output tiles.
    input  wire                   valid_e4,  // Signed products at E4 are valid.
    input  wire [1:0]             weight_code, // E1 radix-4 plane weight.
    input  wire [NC-1:0]          shift_col, // Selected columns load preceding row sums.
    input  wire [2*NC*32-1:0]     from_above,
    input  wire [5:0]             digit,     // Two unsigned 3-bit magnitudes, 0..4.
    input  wire [1:0]             act_neg,   // Row sign at E1.
    input  wire [4*NC-1:0]        weight,    // Signed W4 columns at E1, LSB first.
`ifdef V2_ROW_ZERO_GATE
    input  wire                   ce_e1,     // E1 row-pair enable (hold operands when pair==0).
    input  wire                   ce_e2,     // E2 row-pair enable (DSP MREG / signs_e2).
    input  wire                   ce_e3,     // E3 row-pair enable (DSP PREG / signs_e3).
    input  wire [1:0]             row_ce_e4, // E4 single-row enable (signed_e4).
    input  wire [1:0]             row_ce_e5, // E5 single-row enable (term_e5 & ACC enable).
`endif
    output wire [2*NC*32-1:0]     sums       // Local ACC32 words, row-major.
);
    (* max_fanout = 16 *) reg [5:0] digit_e1;
    reg [1:0] weight_code_e1, weight_code_e2, weight_code_e3, weight_code_e4;
    reg [4*NC-1:0] magnitude_e1;
    wire [NC-1:0] weight_neg;
    (* shreg_extract = "no" *) reg [NC+1:0] signs_e1, signs_e2, signs_e3;
    // One control driver per physical packing cluster, even for an all-zero tile.
    (* DONT_TOUCH = "yes" *) reg clear_e5;
`ifdef V2_ROW_ZERO_GATE
    (* DONT_TOUCH = "yes" *) reg [1:0] row_valid_e5;
`else
    (* DONT_TOUCH = "yes" *) reg valid_e5;
`endif
    wire [6*2*NC-1:0] magnitudes_e3;
    genvar row, col;
    generate
        for (col = 0; col < NC; col = col + 1) begin : g_abs_w4
            wire [3:0] raw = weight[4*col +: 4];
            assign weight_neg[col] = raw[3];
`ifdef V2_ROW_ZERO_GATE
            always @(posedge clk)
                if (ce_e1)
                    magnitude_e1[4*col +: 4] <= raw[3] ? -raw : raw;
`else
            always @(posedge clk)
                magnitude_e1[4*col +: 4] <= raw[3] ? -raw : raw;
`endif
        end
    endgenerate
`ifdef V2_ROW_ZERO_GATE
    always @(posedge clk) begin
        if (ce_e1) begin
            digit_e1 <= digit;
            weight_code_e1 <= weight_code;
            signs_e1 <= {act_neg, weight_neg};
        end
        if (ce_e2) begin
            weight_code_e2 <= weight_code_e1;
            signs_e2 <= signs_e1;
        end
        if (ce_e3) begin
            weight_code_e3 <= weight_code_e2;
            signs_e3 <= signs_e2;
        end
        if (|row_ce_e4)
            weight_code_e4 <= weight_code_e3;
        clear_e5 <= ACC_CLEAR_INCLUDES_RST ? acc_clear : (rst || acc_clear);
`ifdef V2_SOFT16_PLANE
        row_valid_e5 <= row_ce_e5;
`else
        row_valid_e5 <= rst ? 2'b0 : row_ce_e5;
`endif
    end
`else
    always @(posedge clk) begin
        digit_e1 <= digit;
        weight_code_e1 <= weight_code;
        weight_code_e2 <= weight_code_e1;
        weight_code_e3 <= weight_code_e2;
        weight_code_e4 <= weight_code_e3;
        signs_e1 <= {act_neg, weight_neg};
        signs_e2 <= signs_e1;
        signs_e3 <= signs_e2;
        clear_e5 <= ACC_CLEAR_INCLUDES_RST ? acc_clear : (rst || acc_clear);
`ifdef V2_SOFT16_PLANE
        // The only consumer is v2_pe_acc.enable. On a reset edge clear_e5
        // is captured alongside valid_e5 and wins at the next ACC update.
        valid_e5 <= valid_e4;
`else
        valid_e5 <= !rst && valid_e4;
`endif
    end
`endif

    generate
        if (NC > 1) begin : g_packed
            // Fixed offsets from rtl/bg_pe: A at 0,18; B at 0,6,12.
            // 4*8=32 fits one 6-bit slot. Both packed operands are positive.
            wire [11:0] padded_w = {{(12-4*NC){1'b0}}, magnitude_e1};
            wire [20:0] packed_a = {digit_e1[5:3], 15'b0, digit_e1[2:0]};
            wire [15:0] packed_b = {padded_w[11:8], 2'b0, padded_w[7:4], 2'b0, padded_w[3:0]};
            wire [47:0] packed_product;
            // DSP48E1 always exposes P[47:0]; only occupied six-bit slots are read.
            wire unused_high = |packed_product[47:36];
            if (NC == 2) begin : g_padding
                wire unused_slots = |{packed_product[35:30], packed_product[17:12]};
            end
            v2_pe_dsp u_product (
                .clk(clk),
                .a(packed_a),
                .b(packed_b),
`ifdef V2_ROW_ZERO_GATE
                .ce_m(ce_e2),
                .ce_p(ce_e3),
`endif
                .product(packed_product)
            );
            for (row = 0; row < 2; row = row + 1) begin : g_row
                for (col = 0; col < NC; col = col + 1) begin : g_col
                    assign magnitudes_e3[6*(row*NC+col) +: 6] = packed_product[18*row+6*col +: 6];
                end
            end
        end else begin : g_single_column
            // A one-column tail uses two fabric shift/add lanes and the same latency.
            wire [5:0] w = {2'b0, magnitude_e1};
            for (row = 0; row < 2; row = row + 1) begin : g_row
                wire [2:0] d = digit_e1[3*row +: 3];
                wire [5:0] low = d[0] ? w : 6'd0;
                wire [5:0] high = d[1] ? (w << 1) : 6'd0;
                (* use_dsp = "no" *) reg [5:0] magnitude_e2;
                reg [5:0] magnitude_e3;
                always @(posedge clk) begin
`ifdef V2_ROW_ZERO_GATE
                    if (ce_e2)
                        magnitude_e2 <= d[2] ? (w << 2) : (low + high);
                    if (ce_e3)
                        magnitude_e3 <= magnitude_e2;
`else
                    magnitude_e2 <= d[2] ? (w << 2) : (low + high);
                    magnitude_e3 <= magnitude_e2;
`endif
                end
                assign magnitudes_e3[6*row +: 6] = magnitude_e3;
            end
        end
        for (row = 0; row < 2; row = row + 1) begin : g_row_acc
            for (col = 0; col < NC; col = col + 1) begin : g_col_acc
                localparam integer LANE = row*NC+col;
                wire signed [6:0] magnitude = $signed({1'b0, magnitudes_e3[6*LANE +: 6]});
                reg signed [6:0] signed_e4;
                wire signed [12:0] extended_e4 = {{6{signed_e4[6]}}, signed_e4};
                reg signed [12:0] term_e5;
                always @(posedge clk) begin
`ifdef V2_ROW_ZERO_GATE
                    if (row_ce_e4[row])
                        signed_e4 <= (signs_e3[NC+row] ^ signs_e3[col]) ? -magnitude : magnitude;
                    if (row_ce_e5[row]) begin
`ifdef V2_SOFT16_PLANE
                        term_e5 <= extended_e4;
`else
                        term_e5 <= extended_e4 <<< {weight_code_e4, 1'b0};
`endif
                    end
`else
                    signed_e4 <= (signs_e3[NC+row] ^ signs_e3[col]) ? -magnitude : magnitude;
`ifdef V2_SOFT16_PLANE
                    term_e5 <= extended_e4; // radix weighting belongs to the consumer after drain
`else
                    term_e5 <= extended_e4 <<< {weight_code_e4, 1'b0};
`endif
`endif
                end
                v2_pe_acc u_acc (
                    .clk(clk),
                    .clear(clear_e5),
`ifdef V2_ROW_ZERO_GATE
                    .enable(row_valid_e5[row]),
`else
                    .enable(valid_e5),
`endif
                    .term(term_e5),
                    .row_shift(shift_col[col]),
                    .from_above(from_above[32*LANE +: 32]),
                    .sum(sums[32*LANE +: 32])
                );
            end
        end
    endgenerate
endmodule
`default_nettype wire
