// Two-row packed W4 cluster. E1 accepts, E2/E3 multiply, E4 restores
// the sign and E5 accumulates. Plane weighting is done only in ACC24.
`timescale 1ns/1ps
`default_nettype none
module v4_pe_cluster #(
    parameter integer NC = 3,
    parameter integer PLANE_W = 12
) (
    input  wire                   clk,       // Rising edge.
    input  wire                   acc_clear, // Clear between output tiles.
    input  wire                   valid_e4,  // Registered E4 products valid for E5.
    input  wire [NC-1:0]          shift_col, // Selected columns load preceding row sums.
    input  wire [2*NC*PLANE_W-1:0]     from_above,
    input  wire [5:0]             digit,     // Two unsigned 3-bit magnitudes, 0..4.
    input  wire [1:0]             act_neg,   // Row sign at E1.
    input  wire [4*NC-1:0]        weight,    // Signed W4 columns at E1, LSB first.
`ifdef V2_ROW_ZERO_GATE
    input  wire                   ce_e1,     // E1 row-pair enable (hold operands when pair==0).
    input  wire                   ce_e2,     // E2 row-pair enable (DSP MREG / signs_e2).
    input  wire                   ce_e3,     // E3 row-pair enable (DSP PREG / signs_e3).
    input  wire [1:0]             row_ce_e4, // E4 single-row enable (signed_e4).
    input  wire [1:0]             row_ce_e5, // E5 single-row ACC enable.
`endif
    output wire [2*NC*PLANE_W-1:0]     sums       // Signed plane sums, row-major.
);
    (* max_fanout = 16 *) reg [5:0] digit_e1;
    reg [4*NC-1:0] magnitude_e1;
    wire [NC-1:0] weight_neg;
    (* shreg_extract = "no" *) reg [NC+1:0] signs_e1, signs_e2, signs_e3;
    // The array includes reset in the clear branch. Keep this local
    // register for fanout. Clear is issued before the first operand.
    (* DONT_TOUCH = "yes" *) reg clear_q;
    always @(posedge clk)
        clear_q <= acc_clear;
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
            signs_e1 <= {act_neg, weight_neg};
        end
        if (ce_e2) begin
            signs_e2 <= signs_e1;
        end
        if (ce_e3) begin
            signs_e3 <= signs_e2;
        end
    end
`else
    always @(posedge clk) begin
        digit_e1 <= digit;
        signs_e1 <= {act_neg, weight_neg};
        signs_e2 <= signs_e1;
        signs_e3 <= signs_e2;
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
                always @(posedge clk)
`ifdef V2_ROW_ZERO_GATE
                    if (row_ce_e4[row])
`endif
                        signed_e4 <= (signs_e3[NC+row] ^ signs_e3[col]) ? -magnitude : magnitude;

                // E5 consumes E4 directly, including valid bubbles and the
                // last product before a snapshot. No product forwarding FF.
`ifdef V2_ROW_ZERO_GATE
                wire acc_enable = row_ce_e5[row];
`else
                wire acc_enable = valid_e4;
`endif
                // No early drain. Addition wraps modulo 2**PLANE_W.
                wire signed [PLANE_W-1:0] term = {{(PLANE_W-7){signed_e4[6]}}, signed_e4};
                (* use_dsp = "no", use_dsp48 = "no" *) reg signed [PLANE_W-1:0] partial_q;
                always @(posedge clk) begin
                    if (clear_q)
                        partial_q <= '0;
                    else if (shift_col[col])
                        partial_q <= from_above[PLANE_W*LANE +: PLANE_W];
                    else if (acc_enable)
                        partial_q <= partial_q + term;
                end
                assign sums[PLANE_W*LANE +: PLANE_W] = partial_q;
            end
        end
    endgenerate
endmodule
`default_nettype wire
