// =====================================================================
// File: result_reader.v
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl_v2/output/result_reader.v
// Date: 2026-10-27
// Parameters: P=2/4/8 (default8), C=16..256 step16 (default256),
// USE_DSP48E1=0/1 (default0); fixed geometry: config_v2.vh.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
// =====================================================================
// result_reader -- serialize frozen accumulators with channel parameters.
// Spec: 03_MODULES.md M10; 02_PROTOCOLS.md sections 4 and 5.
//
// One registered output slot holds the complete qin beat under stall.
// A consumed beat is replaced by its successor at the same edge, giving
// one beat/clock after the initial fill. Only qin_fire advances indices.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"

module result_reader (
    // Core rising-edge clock; spec 08 timing budget.
    input  wire                       clk,
    // Synchronous active-high reset; cancels valid/ownership.
    input  wire                       rst,
    // Static CMD128, spec 02 section 3; locked through status fire.
    input  wire [`V2_CMD_W-1:0]       context_i,
    // Event: one sampled edge clears job state and accumulators.
    input  wire                       start,
    // Level: EMIT freezes sums and enables result reading.
    input  wire                       emit_enable,
    // Static in EMIT; signed32 at bit (token*C+channel)*32.
    input  wire [`V2_P*`V2_C*32-1:0] sum_tile,
    // Static QPARAM64 per channel, lane0 at LSB; spec 02 section 2.
    input  wire [64*`V2_C-1:0]        qtable,

    // Producer valid; holds with payload until ready or reset.
    output wire                       qin_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    input  wire                       qin_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M10 in 03_MODULES.md.
    output reg  [`V2_QIN_W-1:0]       qin_payload,
    // Level: all M*N qin beats consumed and output slot empty.
    output wire                       reader_empty
);
    wire [15:0] job_id   = context_i[23:8];
    wire [31:0] m_base   = context_i[55:24];
    wire [31:0] n_base   = context_i[87:56];
    wire [3:0]  m_count  = context_i[91:88];
    wire [8:0]  n_count  = context_i[100:92];
    wire        out_int4 = (context_i[122:119] == 4'd4);

    reg [3:0] token_index_q;
    reg [8:0] channel_index_q;
    reg       qin_valid_q;
    reg       done_q;

    assign qin_valid    = !rst && !start && emit_enable && qin_valid_q;
    assign reader_empty = done_q && !qin_valid_q;
    wire qin_fire = qin_valid && qin_ready;

    // Select the current item for an empty-slot fill, or the next item
    // for a consume/refill. Last is consumed without refilling the slot.
    reg [3:0] read_token_index;
    reg [8:0] read_channel_index;
    always @(*) begin
        read_token_index   = token_index_q;
        read_channel_index = channel_index_q;
        if (qin_fire && !qin_payload[81]) begin
            if (channel_index_q == n_count - 9'd1) begin
                read_token_index   = token_index_q + 4'd1;
                read_channel_index = 9'd0;
            end else begin
                read_channel_index = channel_index_q + 9'd1;
            end
        end
    end

    wire [31:0] m_index = m_base + {28'd0, read_token_index};
    wire [31:0] n_index = n_base + {23'd0, read_channel_index};
    wire first = (read_token_index == 4'd0) && (read_channel_index == 9'd0);
    wire last  = (read_token_index == m_count - 4'd1) &&
                 (read_channel_index == n_count - 9'd1);

    // qin is LSB-first: meta82, acc32, bias32, exponent7, format1.
    // CHECK has already established shape, coordinate and exponent bounds.
    localparam [31:0] CHANNEL_COUNT = `V2_C;
    wire [31:0] read_acc_word_index =
        {28'd0, read_token_index} * CHANNEL_COUNT + {23'd0, read_channel_index};
    wire [31:0] read_acc_bit_offset = read_acc_word_index << 5;
    wire [31:0] read_param_bit_offset = {17'd0, read_channel_index, 6'd0};
    wire [81:0] read_meta = {last, first, n_index, m_index, job_id};
    wire [31:0] read_acc = sum_tile[read_acc_bit_offset +: 32];
    wire [31:0] read_bias = qtable[read_param_bit_offset +: 32];
    wire [6:0] read_scale_exp = qtable[read_param_bit_offset+32'd32 +: 7];
    wire [`V2_QIN_W-1:0] read_payload =
        {out_int4, read_scale_exp, read_bias, read_acc, read_meta};

    always @(posedge clk) begin
        if (rst) begin
            token_index_q   <= 4'd0;
            channel_index_q <= 9'd0;
            qin_valid_q     <= 1'b0;
            done_q          <= 1'b1;
            qin_payload     <= {`V2_QIN_W{1'b0}};
        end else if (start) begin
            token_index_q   <= 4'd0;
            channel_index_q <= 9'd0;
            qin_valid_q     <= 1'b0;
            done_q          <= 1'b0;
        end else if (qin_fire) begin
            if (qin_payload[81]) begin
                // Keep done set until the next START, even while the
                // quantizer and external out channel drain the last beat.
                qin_valid_q <= 1'b0;
                done_q      <= 1'b1;
            end else begin
                token_index_q   <= read_token_index;
                channel_index_q <= read_channel_index;
                qin_payload     <= read_payload;
                qin_valid_q     <= 1'b1;
            end
        end else if (emit_enable && !done_q && !qin_valid_q) begin
            qin_payload <= read_payload;
            qin_valid_q <= 1'b1;
        end
    end

    `ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!rst && !start && qin_fire) begin
            if (token_index_q >= m_count || channel_index_q >= n_count)
                $fatal(1, "result_reader: output cursor out of range");
            if (qin_payload[15:0] !== job_id)
                $fatal(1, "result_reader: context changed with a pending beat");
        end
    end
    `endif
endmodule

`default_nettype wire
