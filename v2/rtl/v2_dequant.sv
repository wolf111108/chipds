// =====================================================================
// File / 文件: v2_dequant.sv
// Author: wolf111108 | Contact / 联系: github.com/wolf111108/chipds/issues
// Revision / 版本: 1.0, 2026-11-23
// EN: Stream signed ACC32 times a power of two as normal IEEE binary32.
// CN: 将有符号 ACC32 乘以二的幂，按最近偶数舍入输出 FP32 编码。
// TAG_W >= 1 (default 1) opaque tag bits / 随数据传递的标签位宽。
// One input/edge; four stages, no stalls. Parent reserves output space.
// 单时钟上升沿，四级流水；同步高复位清有效位，数据寄存器无需复位。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module v2_dequant #(
    parameter integer TAG_W = 1
) (
    input  wire                    clk,       // Core clock.
    input  wire                    rst,       // Cancel all in-flight samples.
    input  wire                    in_valid,  // One sample on every high edge.
    input  wire signed [31:0]      in_acc,    // Two's complement integer.
    input  wire signed [6:0]       in_exp,    // Combined scale exponent -64..63.
    input  wire [TAG_W-1:0]        in_tag,    // Valid with in_acc.
    output wire                    out_valid, // Sample leaves the pipeline.
    output wire signed [31:0]      out_acc,   // Unmodified diagnostic value.
    output reg  [31:0]             out_fp32,  // IEEE 754 bits; zero is +0.
    output wire [TAG_W-1:0]        out_tag    // Metadata for this sample.
);
    // Normalize in byte- and bit-granularity stages, then round once.
    reg [31:0] magnitude_q;
    reg signed [6:0] scale_q;
    wire [1:0] byte_shift = (|magnitude_q[31:24]) ? 2'd0 :
                            (|magnitude_q[23:16]) ? 2'd1 :
                            (|magnitude_q[15:8])  ? 2'd2 : 2'd3;
    reg [31:0] coarse_q;
    reg [1:0] byte_shift_q;
    reg [7:0] base_exp_q;
    wire [2:0] bit_shift = coarse_q[31] ? 3'd0 : coarse_q[30] ? 3'd1 :
                           coarse_q[29] ? 3'd2 : coarse_q[28] ? 3'd3 :
                           coarse_q[27] ? 3'd4 : coarse_q[26] ? 3'd5 :
                           coarse_q[25] ? 3'd6 : 3'd7;
    reg [31:0] normalized_q;
    reg [7:0] exponent_q;
    wire round_up = normalized_q[7] &&
                    ((|normalized_q[6:0]) || normalized_q[8]);
    // The hidden leading one is implicit. A fraction carry advances the exponent.
    wire [23:0] rounded = {1'b0, normalized_q[30:8]} + {23'd0, round_up};
    wire [7:0] final_exp = exponent_q + {7'd0, rounded[23]};

    reg [3:0] valid_q;
    reg [31:0] acc_q [0:3];
    reg [TAG_W-1:0] tag_q [0:3];
    integer stage;
    always @(posedge clk) begin
        if (rst)
            valid_q <= 4'b0;
        else
            valid_q <= {valid_q[2:0], in_valid};

        acc_q[0] <= in_acc;
        tag_q[0] <= in_tag;
        for (stage = 1; stage < 4; stage = stage + 1) begin
            acc_q[stage] <= acc_q[stage-1];
            tag_q[stage] <= tag_q[stage-1];
        end

        // Unsigned magnitude also represents abs(INT32_MIN) = 2^31.
        magnitude_q <= in_acc[31] ? (~$unsigned(in_acc) + 32'd1) : $unsigned(in_acc);
        scale_q <= in_exp;
        coarse_q <= magnitude_q << {byte_shift, 3'b000};
        byte_shift_q <= byte_shift;
        // base exponent = 127 + 31 + scale; all final exponents are normal.
        base_exp_q <= 8'd158 + {scale_q[6], scale_q};
        normalized_q <= coarse_q << bit_shift;
        exponent_q <= base_exp_q - {3'b000, byte_shift_q, bit_shift};
        if (normalized_q[31])
            out_fp32 <= {acc_q[2][31], final_exp, rounded[22:0]};
        else
            out_fp32 <= 32'b0;
    end
    assign out_valid = valid_q[3];
    assign out_acc = $signed(acc_q[3]);
    assign out_tag = tag_q[3];
endmodule

`default_nettype wire
