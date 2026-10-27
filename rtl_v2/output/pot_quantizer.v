// =====================================================================
// File: pot_quantizer.v
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl_v2/output/pot_quantizer.v
// Date: 2026-10-27
// Parameters: P=2/4/8 (default8), C=16..256 step16 (default256),
// USE_DSP48E1=0/1 (default0); fixed geometry: config_v2.vh.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
// =====================================================================
// pot_quantizer -- bias33 -> PoT/RNE64 -> saturate/format8.
// Spec: docs/spec_v2/05_QUANTIZER.md, sections 5 through 8.
//
// Three elastic stages carry their own format, exponent and metadata.
// Arithmetic stays signed and full width until rounding and saturation.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module pot_quantizer (
    // Core rising-edge clock; spec 08 timing budget.
    input  wire               clk,
    // Synchronous active-high reset; cancels valid/ownership.
    input  wire               rst,

    // Producer valid; holds with payload until ready or reset.
    input  wire               in_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    output wire               in_ready,
    // Valid with in_valid; signed32 accumulator, spec 05.
    input  wire signed [31:0] in_acc,
    // Valid with in_valid; signed32 per-channel bias, spec 05.
    input  wire signed [31:0] in_bias,
    // Valid with in_valid; signed7 exponent, legal -31..31.
    input  wire signed [6:0]  in_scale_exp,
    // Valid with in_valid; 1=Q4 sign-extended to 8bit, 0=Q8.
    input  wire               in_out_int4,
    // Valid with in_valid; META82, LSB-first layout in spec 05.
    input  wire [81:0]        in_meta,

    // Producer valid; holds with payload until ready or reset.
    output wire               out_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    input  wire               out_ready,
    // Valid with out_valid; saturated signed8, Q4 sign-extended.
    output reg signed [7:0]   out_q,
    // Valid with out_valid; rounded value was outside Q4/Q8.
    output reg                out_saturated,
    // Valid with out_valid; unchanged META82, spec 05.
    output reg [81:0]         out_meta
);
    reg               s0_valid_q;
    reg signed [32:0] s0_sum_q;
    reg signed [6:0]  s0_scale_exp_q;
    reg               s0_out_int4_q;
    reg [81:0]        s0_meta_q;

    reg               s1_valid_q;
    reg signed [63:0] s1_scaled_q;
    reg               s1_out_int4_q;
    reg [81:0]        s1_meta_q;

    reg               s2_valid_q;

    // A stage can accept if empty or if its current beat advances.
    wire s2_ready = !s2_valid_q || out_ready;
    wire s1_ready = !s1_valid_q || s2_ready;
    wire s0_ready = !s0_valid_q || s1_ready;
    assign in_ready  = !rst && s0_ready;
    assign out_valid = !rst && s2_valid_q;

    // S1: extend before shifting. The allowed extrema fit signed64,
    // including (-2^32) << 31 = -2^63.
    wire signed [63:0] sum_extended = $signed({{31{s0_sum_q[32]}}, s0_sum_q});
    wire [5:0] right_shift_count = ~s0_scale_exp_q[5:0] + 6'd1;

    // Five explicit barrel stages implement shifts 0..31. The right
    // path is used only for a negative exponent, hence count is 1..31.
    wire signed [63:0] right_1, right_2, right_4, right_8, floor_value;
    assign right_1     = right_shift_count[0] ? (sum_extended >>> 1) : sum_extended;
    assign right_2     = right_shift_count[1] ? (right_1 >>> 2) : right_1;
    assign right_4     = right_shift_count[2] ? (right_2 >>> 4) : right_2;
    assign right_8     = right_shift_count[3] ? (right_4 >>> 8) : right_4;
    assign floor_value = right_shift_count[4] ? (right_8 >>> 16) : right_8;

    // prefix_or[k] = OR(sum[k-1:0]); prefix_or[0] implements the n=1
    // empty sticky field. Restrict the index width so the unused e>=0
    // right path also never creates an out-of-range array selection.
    wire [31:0] prefix_or;
    assign prefix_or[0] = 1'b0;
    genvar bit_index;
    generate
        for (bit_index = 1; bit_index < 32; bit_index = bit_index + 1) begin : g_prefix_or
            assign prefix_or[bit_index] = prefix_or[bit_index-1] | s0_sum_q[bit_index-1];
        end
    endgenerate
    wire [4:0] guard_index = right_shift_count[4:0] - 5'd1;
    wire guard_bit = s0_sum_q[{1'b0, guard_index}];
    wire sticky_bit = prefix_or[guard_index];
    wire round_increment = guard_bit && (sticky_bit || floor_value[0]);
    wire signed [63:0] rounded_value =
        floor_value + (round_increment ? 64'sd1 : 64'sd0);

    wire signed [63:0] left_1, left_2, left_4, left_8, left_value;
    assign left_1     = s0_scale_exp_q[0] ? (sum_extended <<< 1) : sum_extended;
    assign left_2     = s0_scale_exp_q[1] ? (left_1 <<< 2) : left_1;
    assign left_4     = s0_scale_exp_q[2] ? (left_2 <<< 4) : left_2;
    assign left_8     = s0_scale_exp_q[3] ? (left_4 <<< 8) : left_4;
    assign left_value = s0_scale_exp_q[4] ? (left_8 <<< 16) : left_8;
    wire signed [63:0] scaled_value =
        s0_scale_exp_q[6] ? rounded_value : left_value;

    // S2: saturation follows RNE. Exactly reaching a boundary is not
    // saturation; Q4 negatives retain their signed8 representation.
    localparam signed [63:0] INT8_MIN = -64'sd128;
    localparam signed [63:0] INT8_MAX =  64'sd127;
    localparam signed [63:0] INT4_MIN = -64'sd8;
    localparam signed [63:0] INT4_MAX =  64'sd7;
    wire signed [63:0] lower_bound = s1_out_int4_q ? INT4_MIN : INT8_MIN;
    wire signed [63:0] upper_bound = s1_out_int4_q ? INT4_MAX : INT8_MAX;
    wire below_range = (s1_scaled_q < lower_bound);
    wire above_range = (s1_scaled_q > upper_bound);
    wire signed [63:0] saturated_value =
        below_range ? lower_bound : (above_range ? upper_bound : s1_scaled_q);

    always @(posedge clk) begin
        if (rst) begin
            s0_valid_q <= 1'b0;
            s1_valid_q <= 1'b0;
            s2_valid_q <= 1'b0;
        end else begin
            if (s2_ready) begin
                s2_valid_q <= s1_valid_q;
                if (s1_valid_q) begin
                    out_q         <= $signed(saturated_value[7:0]);
                    out_saturated <= below_range || above_range;
                    out_meta      <= s1_meta_q;
                end
            end
            if (s1_ready) begin
                s1_valid_q <= s0_valid_q;
                if (s0_valid_q) begin
                    s1_scaled_q   <= scaled_value;
                    s1_out_int4_q <= s0_out_int4_q;
                    s1_meta_q     <= s0_meta_q;
                end
            end
            if (s0_ready) begin
                s0_valid_q <= in_valid;
                if (in_valid) begin
                    s0_sum_q <= $signed({in_acc[31], in_acc}) +
                                $signed({in_bias[31], in_bias});
                    s0_scale_exp_q <= in_scale_exp;
                    s0_out_int4_q  <= in_out_int4;
                    s0_meta_q      <= in_meta;
                end
            end
        end
    end

    `ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!rst && in_valid && in_ready) begin
            if ((in_scale_exp >= -7'sd31 && in_scale_exp <= 7'sd31) !== 1'b1)
                $fatal(1, "pot_quantizer: exponent must be known and within -31..31");
        end
    end
    `endif
endmodule

`default_nettype wire
