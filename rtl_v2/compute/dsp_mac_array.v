// =====================================================================
// File: dsp_mac_array.v
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl_v2/compute/dsp_mac_array.v
// Date: 2026-10-27
// Parameters: P=2/4/8 (default8), C=16..256 step16 (default256),
// USE_DSP48E1=0/1 (default0); fixed geometry: config_v2.vh.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
// =====================================================================
// dsp_mac_array -- output-stationary P x C accumulator array.
// Spec: 03_MODULES.md M09; 04_STATES_TIMING.md section 4.
//
// A packet accepted at E1 updates every 2x2 core at E4. The retirement
// event is the valid bit BEFORE that edge, not registered commit_valid.
// ce stays high through bubbles so the last accepted packet can drain.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"

module dsp_mac_array (
    // Core rising-edge clock; spec 08 timing budget.
    input  wire                       clk,
    // Synchronous active-high reset; cancels valid/ownership.
    input  wire                       rst,
    // Static CMD128, spec 02 section 3; locked through status fire.
    input  wire [`V2_CMD_W-1:0]       context_i,
    // Event: one sampled edge clears job state and accumulators.
    input  wire                       start,
    // Level: RUN/DRAIN admit MAC; pipeline always drains bubbles.
    input  wire                       mac_enable,

    // Producer valid; holds with payload until ready or reset.
    input  wire                       mac_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    output wire                       mac_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M09 in 03_MODULES.md.
    input  wire [`V2_MAC_W-1:0]       mac_payload,

    // Event strobe (no ready); spec 02 section 5.
    output wire                       mac_retire_valid,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M09 in 03_MODULES.md.
    output wire [44:0]                mac_retire_payload,
    // Level: no accepted MAC remains in the three pipeline stages.
    output wire                       pipe_empty,
    // Static in EMIT; signed32 at bit (token*C+channel)*32.
    output wire [`V2_P*`V2_C*32-1:0] sum_tile
);
    // Packet fields are LSB-first, exactly as in 02_PROTOCOLS.md.
    wire [15:0]        mac_job_id   = mac_payload[15:0];
    wire [15:0]        mac_tile_seq = mac_payload[31:16];
    wire [2:0]         mac_bg_index = mac_payload[34:32];
    wire [9:0]         mac_k_abs    = mac_payload[44:35];
    wire [2*`V2_P-1:0] mac_bg       = mac_payload[45 +: 2*`V2_P];
    wire [`V2_P-1:0]   mac_sign     = mac_payload[45+2*`V2_P +: `V2_P];
    wire [8*`V2_C-1:0] mac_weight   = mac_payload[45+3*`V2_P +: 8*`V2_C];

    wire [3:0] m_count     = context_i[91:88];
    wire [8:0] n_count     = context_i[100:92];
    wire       weight_int4 = (context_i[118:115] == 4'd4);
    wire [4:0] mac_shift   = {1'b0, mac_bg_index, 1'b0};
    wire last_bg = (mac_bg_index == 3'd0);

    assign mac_ready = !rst && !start && mac_enable;
    wire mac_fire = mac_valid && mac_ready;

    // Shadow stages correspond to DSP A/B, M and P registers.
    reg [2:0]  shadow_valid_q;
    reg [44:0] shadow_tag_q [0:2];
    integer stage_index;
    always @(posedge clk) begin
        if (rst || start) begin
            shadow_valid_q <= 3'b000;
            for (stage_index = 0; stage_index < 3; stage_index = stage_index + 1)
                shadow_tag_q[stage_index] <= 45'd0;
        end else begin
            shadow_valid_q <= {shadow_valid_q[1:0], mac_fire};
            if (mac_fire)
                shadow_tag_q[0] <= {mac_k_abs, mac_bg_index,
                                    mac_tile_seq, mac_job_id};
            if (shadow_valid_q[0])
                shadow_tag_q[1] <= shadow_tag_q[0];
            if (shadow_valid_q[1])
                shadow_tag_q[2] <= shadow_tag_q[1];
        end
    end

    assign mac_retire_valid   = !rst && !start && shadow_valid_q[2];
    assign mac_retire_payload = shadow_tag_q[2];
    assign pipe_empty         = (shadow_valid_q == 3'b000);

    // Mask inputs defensively even though BSC/join already mask them.
    // Clearing BOTH BG and sign prevents LSB +1 compensation on padding.
    // Masking the small input vectors also avoids a P*C*32 output mux.
    wire [2*`V2_P-1:0] active_bg;
    wire [`V2_P-1:0]   active_sign;
    wire [8*`V2_C-1:0] active_weight;
    genvar token_index, channel_index;
    generate
        for (token_index = 0; token_index < `V2_P; token_index = token_index + 1) begin : g_token_mask
            localparam [3:0] TOKEN_INDEX = token_index;
            wire token_active = (TOKEN_INDEX < m_count);
            assign active_bg[2*token_index +: 2] =
                token_active ? mac_bg[2*token_index +: 2] : 2'b00;
            assign active_sign[token_index] =
                token_active ? mac_sign[token_index] : 1'b0;
        end
        for (channel_index = 0; channel_index < `V2_C; channel_index = channel_index + 1) begin : g_channel_mask
            localparam [8:0] CHANNEL_INDEX = channel_index;
            assign active_weight[8*channel_index +: 8] =
                (CHANNEL_INDEX < n_count) ? mac_weight[8*channel_index +: 8] : 8'd0;
        end
    endgenerate

    `ifndef SYNTHESIS
    // The registered core commit is checked one edge after retirement.
    reg expected_commit_q;
    always @(posedge clk) begin
        if (rst || start)
            expected_commit_q <= 1'b0;
        else
            expected_commit_q <= shadow_valid_q[2];

        if (!rst && mac_fire) begin
            if (mac_job_id !== context_i[23:8])
                $fatal(1, "dsp_mac_array: job tag mismatch");
            if ({1'b0, mac_bg_index} >= (context_i[114:111] >> 1))
                $fatal(1, "dsp_mac_array: BG index out of range");
            if (mac_k_abs >= context_i[110:101])
                $fatal(1, "dsp_mac_array: K index out of range");
        end
    end
    `endif

    // Every core receives the same valid/reset/CE. Four outputs map back
    // to token-major order: bit offset = (token*C + channel)*32.
    genvar token_pair, channel_pair;
    generate
        for (token_pair = 0; token_pair < `V2_P/2; token_pair = token_pair + 1) begin : g_token_pair
            for (channel_pair = 0; channel_pair < `V2_C/2; channel_pair = channel_pair + 1) begin : g_channel_pair
                wire signed [31:0] acc00, acc01, acc10, acc11;
                wire commit_valid;
                wire core_done;
                wire signed [7:0] weight0 =
                    $signed(active_weight[16*channel_pair +: 8]);
                wire signed [7:0] weight1 =
                    $signed(active_weight[16*channel_pair+8 +: 8]);
                bg_dsp_mac_2x2 #(
                    .USE_DSP48E1(`V2_USE_DSP48E1),
                    .ACC_WIDTH(32)
                ) u_bg_dsp_mac_2x2 (
                    .clk(clk),
                    .rst(rst),
                    .ce(1'b1),
                    .clear(start),
                    .in_valid(mac_fire),
                    .in_last(1'b0),
                    .in_shift(mac_shift),
                    .bg0(active_bg[4*token_pair +: 2]),
                    .bg1(active_bg[4*token_pair+2 +: 2]),
                    .sign0(active_sign[2*token_pair]),
                    .sign1(active_sign[2*token_pair+1]),
                    .last_bg(last_bg),
                    .weight_int4(weight_int4),
                    .weight0(weight0),
                    .weight1(weight1),
                    .commit_valid(commit_valid),
                    .done(core_done),
                    .acc00(acc00),
                    .acc01(acc01),
                    .acc10(acc10),
                    .acc11(acc11)
                );

                assign sum_tile[32*((2*token_pair)*`V2_C + 2*channel_pair) +: 32] = $unsigned(acc00);
                assign sum_tile[32*((2*token_pair)*`V2_C + 2*channel_pair+1) +: 32] = $unsigned(acc01);
                assign sum_tile[32*((2*token_pair+1)*`V2_C + 2*channel_pair) +: 32] = $unsigned(acc10);
                assign sum_tile[32*((2*token_pair+1)*`V2_C + 2*channel_pair+1) +: 32] = $unsigned(acc11);

                `ifndef SYNTHESIS
                always @(posedge clk) begin
                    if (!rst && !start && (commit_valid !== expected_commit_q))
                        $fatal(1, "dsp_mac_array: core retirement is misaligned");
                    if (!rst && !start && (core_done !== 1'b0))
                        $fatal(1, "dsp_mac_array: core done asserted with in_last tied low");
                end
                `endif
            end
        end
    endgenerate
endmodule

`default_nettype wire
