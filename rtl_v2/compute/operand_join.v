// =====================================================================
// File: operand_join.v
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl_v2/compute/operand_join.v
// Date: 2026-10-27
// Parameters: P=2/4/8 (default8), C=16..256 step16 (default256),
// USE_DSP48E1=0/1 (default0); fixed geometry: config_v2.vh.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
// =====================================================================
// operand_join -- reserved weight slots with in-order MAC delivery
// Spec: docs/spec_v2/02_PROTOCOLS.md sections 5/6; 03_MODULES.md M08.
//
// A weight request and its issue packet are accepted atomically. The
// request reserves tail_q until the corresponding head MAC is accepted.
// Responses may arrive out of order, but must match the complete saved
// request tag. No response or MAC uses the live BSC bank after issue_fire.
// =====================================================================
`timescale 1ns/1ps
`include "config_v2.vh"
`default_nettype none

module operand_join #(parameter integer WEIGHT_W = 8) (
    // Core rising-edge clock; spec 08 timing budget.
    input  wire                       clk,
    // Synchronous active-high reset; cancels valid/ownership.
    input  wire                       rst,
    // Static CMD128, spec 02 section 3; locked through status fire.
    input  wire [`V2_CMD_W-1:0]        context_i,
    // Event: one sampled edge clears job state and accumulators.
    input  wire                       start,

    // Producer valid; holds with payload until ready or reset.
    input  wire                       issue_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    output wire                       issue_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M08 in 03_MODULES.md.
    input  wire [`V2_ISSUE_W-1:0]      issue_payload,

    // Producer valid; holds with payload until ready or reset.
    output wire                       w_req_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    input  wire                       w_req_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M08 in 03_MODULES.md.
    output wire [`V2_W_REQ_W-1:0]      w_req_payload,
    // Producer valid; holds with payload until ready or reset.
    input  wire                       w_rsp_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    output wire                       w_rsp_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M08 in 03_MODULES.md.
    input  wire [`V2_W_RSP_BITS(WEIGHT_W)-1:0]      w_rsp_payload,

    // Producer valid; holds with payload until ready or reset.
    output wire                       mac_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    input  wire                       mac_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M08 in 03_MODULES.md.
    output wire [`V2_MAC_BITS(WEIGHT_W)-1:0]        mac_payload,

    // Event: issue and weight request accepted atomically.
    output wire                       issue_fire,
    // Level: no owned join slot or presented weight request.
    output wire                       join_empty
);
    localparam integer TILE_META_W = `V2_TILE_META_W;
    localparam integer SLOT_COUNT  = `V2_JOIN_DEPTH;

    // Four slots are part of the v1 protocol: req_id is exactly two bits.
    reg [`V2_W_REQ_W-1:0] slot_tag_q    [0:SLOT_COUNT-1];
    reg [2*`V2_P-1:0]    slot_bg_q     [0:SLOT_COUNT-1];
    reg [`V2_P-1:0]      slot_sign_q   [0:SLOT_COUNT-1];
    reg [WEIGHT_W*`V2_C-1:0]    slot_weight_q [0:SLOT_COUNT-1];
    reg [SLOT_COUNT-1:0] occupied_q;
    reg [SLOT_COUNT-1:0] weight_valid_q;
    reg [1:0]           head_q;
    reg [1:0]           tail_q;
    reg [2:0]           count_q;

    wire [8:0] channel_count = context_i[100:92];
    wire       slot_available = (count_q < 3'd4);

    // Issue fields follow the LSB-first dictionary in spec 02 section 5.
    wire [15:0] issue_job_id   = issue_payload[15:0];
    wire [15:0] issue_tile_seq = issue_payload[31:16];
    wire [2:0]  issue_bg_index = issue_payload[35:33];
    wire [9:0]  issue_k_base   = issue_payload[51:42];
    wire [3:0]  issue_k_local  = issue_payload[TILE_META_W +: 4];
    wire [2*`V2_P-1:0] issue_bg =
        issue_payload[TILE_META_W+4 +: 2*`V2_P];
    wire [`V2_P-1:0] issue_sign =
        issue_payload[TILE_META_W+4+2*`V2_P +: `V2_P];
    wire [10:0] issue_k_extended =
        {1'b0, issue_k_base} + {7'd0, issue_k_local};
    wire [9:0] issue_k_abs = issue_k_extended[9:0];

    // Only a request fire changes tail_q or copies the BSC lookup data.
    // With a stalled request, the upstream issue packet and tail stay put.
    assign w_req_valid = !rst && !start && issue_valid && slot_available;
    assign w_req_payload = {
        issue_k_abs, issue_bg_index, issue_tile_seq, tail_q, issue_job_id
    };
    assign issue_ready = !rst && !start && slot_available && w_req_ready;
    assign issue_fire  = issue_valid && issue_ready;

    // An occupied slot accepts exactly one response with an exact tag.
    wire [1:0] response_slot = w_rsp_payload[17:16];
    wire [`V2_W_REQ_W-1:0] response_tag =
        w_rsp_payload[`V2_W_REQ_W-1:0];
    wire response_matches =
        occupied_q[response_slot] && !weight_valid_q[response_slot] &&
        (slot_tag_q[response_slot] == response_tag);
    wire [WEIGHT_W*`V2_C-1:0] response_weight =
        w_rsp_payload[`V2_W_REQ_W +: WEIGHT_W*`V2_C];

    assign w_rsp_ready = !rst && !start && w_rsp_valid && response_matches;
    wire w_rsp_fire = w_rsp_valid && w_rsp_ready;

    // The head is the oldest accepted request, regardless of return order.
    wire [`V2_W_REQ_W-1:0] head_tag = slot_tag_q[head_q];
    assign mac_valid = !rst && !start &&
                       occupied_q[head_q] && weight_valid_q[head_q];
    assign mac_payload = {
        slot_weight_q[head_q], slot_sign_q[head_q], slot_bg_q[head_q],
        head_tag[46:37], head_tag[36:34], head_tag[33:18], head_tag[15:0]
    };
    wire mac_fire = mac_valid && mac_ready;

    // A presented but not yet accepted request also keeps the join busy.
    assign join_empty = (count_q == 3'd0) && !w_req_valid;

    integer channel;
    always @(posedge clk) begin
        if (rst || start) begin
            occupied_q     <= {SLOT_COUNT{1'b0}};
            weight_valid_q <= {SLOT_COUNT{1'b0}};
            head_q         <= 2'd0;
            tail_q         <= 2'd0;
            count_q        <= 3'd0;
        end else begin
            if (issue_fire) begin
                slot_tag_q[tail_q]     <= w_req_payload;
                slot_bg_q[tail_q]      <= issue_bg;
                slot_sign_q[tail_q]    <= issue_sign;
                occupied_q[tail_q]     <= 1'b1;
                weight_valid_q[tail_q] <= 1'b0;
                tail_q                <= tail_q + 2'd1;
            end

            if (w_rsp_fire) begin
                for (channel = 0; channel < `V2_C; channel = channel + 1) begin
                    slot_weight_q[response_slot][WEIGHT_W*channel +: WEIGHT_W] <=
                        ($unsigned(channel) < {23'd0, channel_count})
                        ? response_weight[WEIGHT_W*channel +: WEIGHT_W] : {WEIGHT_W{1'b0}};
                end
                weight_valid_q[response_slot] <= 1'b1;
            end

            if (mac_fire) begin
                occupied_q[head_q]     <= 1'b0;
                weight_valid_q[head_q] <= 1'b0;
                head_q                <= head_q + 2'd1;
            end

            // Allocation and release may happen together at distinct slots.
            case ({issue_fire, mac_fire})
                2'b10: count_q <= count_q + 3'd1;
                2'b01: count_q <= count_q - 3'd1;
                default: count_q <= count_q;
            endcase
        end
    end

`ifndef SYNTHESIS
    initial begin
        if (SLOT_COUNT != 4)
            $fatal(1, "operand_join: v1 requires four slots and two-bit req_id");
    end

    // Invalid internal responses are design errors, not recoverable status.
    always @(posedge clk) begin
        if (!rst && !start) begin
            if (w_rsp_valid && (response_matches !== 1'b1))
                $fatal(1, "operand_join: unmatched/duplicate response tag=%h slot=%0d",
                       response_tag, response_slot);
            if (issue_fire && occupied_q[tail_q])
                $fatal(1, "operand_join: allocation overwrites an owned slot");
            if (issue_fire && (issue_k_extended >= `V2_K_MAX))
                $fatal(1, "operand_join: absolute K exceeds the profile");
            if (count_q > 3'd4)
                $fatal(1, "operand_join: occupancy overflow");
            if (mac_fire && (count_q == 3'd0))
                $fatal(1, "operand_join: MAC accepted from an empty queue");
            if (w_rsp_fire && mac_fire && (response_slot == head_q))
                $fatal(1, "operand_join: response overwrites the departing head");
        end
    end
`endif

endmodule

`default_nettype wire
