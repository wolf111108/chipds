// =====================================================================
// File: operand_store.v
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl_v2/memory/operand_store.v
// Date: 2026-11-01
// Parameters: P=2/4/8 (default8), C=16..256 step16 (default256),
// USE_DSP48E1=0/1 (default0); fixed geometry: config_v2.vh.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
// =====================================================================
// operand_store -- loaded operand images and reserved read responses
// Spec: docs/spec_v2/02_PROTOCOLS.md sections 2/5/6; 03_MODULES.md M02.
//
// All region addresses count 128-bit words; data byte zero is the LSB.
// The two read ports have independent credits and independent pipelines.
// E1 accepts a request and reserves a response slot, E2 registers that
// slot's response, and E3 is the earliest response acceptance edge.
// A reserved slot cannot be reused until its response is accepted.
// =====================================================================
`timescale 1ns/1ps
`include "config_v2.vh"
`default_nettype none

module operand_store #(parameter integer WEIGHT_W = 8) (
    // Core rising-edge clock; spec 08 timing budget.
    input  wire                       clk,
    // Synchronous active-high reset; cancels valid/ownership.
    input  wire                       rst,

    // Producer valid; holds with payload until ready or reset.
    input  wire                       load_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    output wire                       load_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M02 in 03_MODULES.md.
    input  wire [`V2_LOAD_W_TOTAL-1:0] load_payload,
    // Producer valid; holds with payload until ready or reset.
    output wire                       load_rsp_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    input  wire                       load_rsp_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M02 in 03_MODULES.md.
    output wire [`V2_LOAD_RSP_W-1:0]   load_rsp_payload,
    // Level: writes permitted only in IDLE.
    input  wire                       load_enable,
    // Level: no unconsumed load response remains.
    output wire                       load_idle,

    // Producer valid; holds with payload until ready or reset.
    input  wire                       act_req_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    output wire                       act_req_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M02 in 03_MODULES.md.
    input  wire [`V2_TILE_META_W-1:0]  act_req_payload,
    // Producer valid; holds with payload until ready or reset.
    output wire                       act_rsp_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    input  wire                       act_rsp_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M02 in 03_MODULES.md.
    output wire [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] act_rsp_payload,

    // Producer valid; holds with payload until ready or reset.
    input  wire                       w_req_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    output wire                       w_req_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M02 in 03_MODULES.md.
    input  wire [`V2_W_REQ_W-1:0]      w_req_payload,
    // Producer valid; holds with payload until ready or reset.
    output wire                       w_rsp_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    input  wire                       w_rsp_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M02 in 03_MODULES.md.
    output wire [`V2_W_RSP_BITS(WEIGHT_W)-1:0]      w_rsp_payload,

    // Static QPARAM64 per channel, lane0 at LSB; spec 02 section 2.
    output wire [64*`V2_C-1:0]         qtable
);
    localparam [31:0] ACT_BG_WORDS =
        (`V2_G_MAX * `V2_SEG_MAX * `V2_BG_BITS + 127) / 128;
    localparam [31:0] ACT_SIGN_WORDS =
        (`V2_SEG_MAX * `V2_SIGN_BITS + 127) / 128;
    localparam integer WEIGHT_WORDS_PER_ROW = (`V2_C * WEIGHT_W + 127) / 128;
    localparam [31:0] WEIGHT_WORDS = `V2_K_MAX * WEIGHT_WORDS_PER_ROW;
    localparam [31:0] QPARAM_WORDS = (8 * `V2_C + 15) / 16;
    localparam [31:0] SEGMENT_STRIDE = `V2_SEG_MAX;
    localparam [31:0] ACT_TILE_BITS = `V2_BG_BITS;
    localparam [31:0] SIGN_TILE_BITS = `V2_SIGN_BITS;
    localparam integer ACT_RESPONSE_W =
        `V2_TILE_META_W + `V2_BG_BITS + `V2_SIGN_BITS;
    localparam integer ACT_DEPTH = `V2_ACT_RSP_DEPTH;
    localparam integer WEIGHT_DEPTH = `V2_W_RSP_DEPTH;

    localparam integer BG_BANKS = (`V2_BG_BITS + 127) / 128;
    localparam integer BG_BANK_WORDS = ACT_BG_WORDS / $unsigned(BG_BANKS);
    localparam integer BG_SELECT_W = $clog2(128*BG_BANKS);
    localparam integer BG_ADDR_W = $clog2(BG_BANK_WORDS);
    localparam integer SIGN_ADDR_W = $clog2(ACT_SIGN_WORDS);
    localparam integer WEIGHT_ADDR_W = $clog2(`V2_K_MAX);

    // Bulk operands use synchronous BRAM banks. The small parameter table
    // remains registers to preserve its whole-table static output contract.
    reg [127:0] qparam_mem   [0:QPARAM_WORDS-1];

    wire [1:0]   load_region    = load_payload[1:0];
    wire [15:0]  load_word_addr = load_payload[17:2];
    wire [127:0] load_data      = load_payload[145:18];
    wire [15:0]  load_strb      = load_payload[161:146];
    // Continuous function evaluation also handles an all-zero initial load
    // address in event-driven simulators; no time-zero process wakeup needed.
    function automatic valid_load_address;
        input [1:0] region;
        input [15:0] word_addr;
        begin
            valid_load_address = 1'b0;
            // All four encodings; X/Z region falls back to invalid.
            case (region)
                2'd0: valid_load_address = ({16'd0, word_addr} < ACT_BG_WORDS);
                2'd1: valid_load_address = ({16'd0, word_addr} < ACT_SIGN_WORDS);
                2'd2: valid_load_address = ({16'd0, word_addr} < WEIGHT_WORDS);
                2'd3: valid_load_address = ({16'd0, word_addr} < QPARAM_WORDS);
            endcase
        end
    endfunction
    wire load_addr_valid = valid_load_address(load_region, load_word_addr);

    // One elastic response slot; a consumed response can be replaced on
    // the same edge. Invalid addresses respond once without changing RAM.
    reg                          load_rsp_valid_q;
    reg [`V2_LOAD_RSP_W-1:0]     load_rsp_payload_q;
    assign load_ready = !rst && load_enable &&
                        (!load_rsp_valid_q || load_rsp_ready);
    assign load_rsp_valid   = !rst && load_rsp_valid_q;
    assign load_rsp_payload = load_rsp_payload_q;
    assign load_idle        = !load_rsp_valid_q;
    wire load_fire     = load_valid && load_ready;
    wire load_rsp_fire = load_rsp_valid && load_rsp_ready;

    integer load_byte;
    always @(posedge clk) begin
        if (rst) begin
            load_rsp_valid_q <= 1'b0;
        end else begin
            if (load_rsp_fire)
                load_rsp_valid_q <= 1'b0;
            if (load_fire) begin
                load_rsp_valid_q   <= 1'b1;
                load_rsp_payload_q <= {
                    load_addr_valid ? 8'd0 : 8'd1, load_word_addr, load_region
                };
                if (load_addr_valid && (load_region == 2'd3)) begin
                    for (load_byte = 0; load_byte < 16; load_byte = load_byte + 1) begin
                        if (load_strb[load_byte])
                            qparam_mem[load_word_addr[$clog2(QPARAM_WORDS)-1:0]][8*load_byte +: 8]
                                <= load_data[8*load_byte +: 8];
                    end
                end
            end
        end
    end

    // QPARAM is an indexed static table, with two channels per load word.
    genvar qchannel;
    generate
        for (qchannel = 0; qchannel < `V2_C; qchannel = qchannel + 1) begin : g_qtable
            assign qtable[64*qchannel +: 64] =
                qparam_mem[qchannel/2][64*(qchannel%2) +: 64];
        end
    endgenerate

    // ACT addresses retain the fixed profile stride even for edge tiles.
    // Every BG pair is naturally aligned and cannot cross a 128-bit word.
    wire [2:0] act_bg_index = act_req_payload[35:33];
    wire [5:0] act_segment  = act_req_payload[41:36];
    wire [31:0] act_bg_bit_base =
        ({29'd0, act_bg_index} * SEGMENT_STRIDE + {26'd0, act_segment}) * ACT_TILE_BITS;
    wire [31:0] act_sign_bit_base = {26'd0, act_segment} * SIGN_TILE_BITS;
    wire act_addr_valid = ({29'd0, act_bg_index} < `V2_G_MAX) &&
                          ({26'd0, act_segment} < `V2_SEG_MAX);

    // Split each wide BG tile across 128-bit banks. P2 packs two tiles
    // per word; its half-word selector must travel with the request tag.
    wire bg_write = load_fire && load_addr_valid && (load_region == 2'd0);
    wire sign_write = load_fire && load_addr_valid && (load_region == 2'd1);
    wire [31:0] bg_write_bank = {16'd0, load_word_addr} % $unsigned(BG_BANKS);
    wire [31:0] bg_write_row = {16'd0, load_word_addr} / $unsigned(BG_BANKS);
    wire [31:0] bg_read_row = (act_bg_bit_base >> 7) / $unsigned(BG_BANKS);
    wire [31:0] sign_read_row = act_sign_bit_base >> 7;
    wire [128*BG_BANKS-1:0] bg_bank_data;
    wire [127:0] sign_bank_data;
    wire act_read_enable;
    reg [BG_SELECT_W-1:0] bg_bit_offset_q;
    reg [6:0] sign_bit_offset_q;
    wire [`V2_BG_BITS-1:0] act_bg_read =
        bg_bank_data[bg_bit_offset_q +: `V2_BG_BITS];
    wire [`V2_SIGN_BITS-1:0] act_sign_read =
        sign_bank_data[sign_bit_offset_q +: `V2_SIGN_BITS];
    genvar bg_bank;
    generate
        for (bg_bank = 0; bg_bank < BG_BANKS; bg_bank = bg_bank + 1) begin : g_bg_bank
            localparam [31:0] BANK_INDEX = bg_bank;
            wire bank_write = bg_write && (bg_write_bank == BANK_INDEX);
            bram_sdp_128 #(
                .DEPTH(BG_BANK_WORDS),
                .ADDR_W(BG_ADDR_W),
                .USE_BRAM_IP(`V2_USE_BRAM_IP)
            ) u_bram_sdp_128 (
                .clk(clk),
                .wr_en(bank_write),
                .wr_addr(bg_write_row[BG_ADDR_W-1:0]),
                .wr_data(load_data),
                .wr_strb(load_strb),
                .rd_en(act_read_enable),
                .rd_addr(bg_read_row[BG_ADDR_W-1:0]),
                .rd_data(bg_bank_data[128*bg_bank +: 128])
            );
        end
    endgenerate
    bram_sdp_128 #(
        .DEPTH(ACT_SIGN_WORDS),
        .ADDR_W(SIGN_ADDR_W),
        .USE_BRAM_IP(`V2_USE_BRAM_IP)
    ) u_bram_sdp_128_sign (
        .clk(clk),
        .wr_en(sign_write),
        .wr_addr(load_word_addr[SIGN_ADDR_W-1:0]),
        .wr_data(load_data),
        .wr_strb(load_strb),
        .rd_en(act_read_enable),
        .rd_addr(sign_read_row[SIGN_ADDR_W-1:0]),
        .rd_data(sign_bank_data)
    );

    // E1 reads the BRAM and registers only tag/slot/selectors. E2 copies
    // its synchronous output into the reserved FIFO slot; E3 may consume.
    // A second data register here would accidentally add a read cycle.
    reg [`V2_TILE_META_W-1:0] act_read_meta_q;
    reg                      act_read_valid_q;
    reg                      act_read_slot_q;
    reg [ACT_RESPONSE_W-1:0] act_response_q [0:ACT_DEPTH-1];
    reg [ACT_DEPTH-1:0]      act_response_valid_q;
    reg                      act_head_q;
    reg                      act_tail_q;
    reg [1:0]                act_reserved_q;

    // No combinational path from response-ready to request-ready.
    assign act_req_ready = !rst && (act_reserved_q < 2'd2);
    assign act_rsp_valid = !rst && act_response_valid_q[act_head_q];
    assign act_rsp_payload = act_response_q[act_head_q];
    wire act_req_fire = act_req_valid && act_req_ready;
    wire act_rsp_fire = act_rsp_valid && act_rsp_ready;
    assign act_read_enable = act_req_fire && act_addr_valid;

    always @(posedge clk) begin
        if (rst) begin
            act_read_valid_q     <= 1'b0;
            act_response_valid_q <= {ACT_DEPTH{1'b0}};
            act_head_q           <= 1'b0;
            act_tail_q           <= 1'b0;
            act_reserved_q       <= 2'd0;
        end else begin
            act_read_valid_q <= act_req_fire;
            if (act_req_fire) begin
                act_read_meta_q    <= act_req_payload;
                bg_bit_offset_q    <= {{(BG_SELECT_W-7){1'b0}}, act_bg_bit_base[6:0]};
                sign_bit_offset_q  <= act_sign_bit_base[6:0];
                act_read_slot_q    <= act_tail_q;
                act_tail_q         <= ~act_tail_q;
            end
            if (act_read_valid_q) begin
                act_response_q[act_read_slot_q]       <= {act_sign_read, act_bg_read, act_read_meta_q};
                act_response_valid_q[act_read_slot_q] <= 1'b1;
            end
            if (act_rsp_fire) begin
                act_response_valid_q[act_head_q] <= 1'b0;
                act_head_q                      <= ~act_head_q;
            end
            case ({act_req_fire, act_rsp_fire})
                2'b10: act_reserved_q <= act_reserved_q + 2'd1;
                2'b01: act_reserved_q <= act_reserved_q - 2'd1;
                default: act_reserved_q <= act_reserved_q;
            endcase
        end
    end

    // Rows are 128-bit aligned. Each word carries 32 W4 lanes or 16 byte lanes.
    wire [9:0] weight_k_abs = w_req_payload[46:37];
    wire weight_addr_valid = (weight_k_abs < `V2_K_MAX);
    wire weight_write = load_fire && load_addr_valid && (load_region == 2'd2);
    wire [31:0] weight_write_bank = {16'd0, load_word_addr} % WEIGHT_WORDS_PER_ROW;
    wire [31:0] weight_write_row = {16'd0, load_word_addr} / WEIGHT_WORDS_PER_ROW;
    wire [128*WEIGHT_WORDS_PER_ROW-1:0] weight_read;
    wire weight_read_enable;
    genvar weight_bank;
    generate
        for (weight_bank = 0; weight_bank < WEIGHT_WORDS_PER_ROW;
             weight_bank = weight_bank + 1) begin : g_weight_bank
            localparam [31:0] BANK_INDEX = weight_bank;
            wire bank_write = weight_write && (weight_write_bank == BANK_INDEX);
            bram_sdp_128 #(
                .DEPTH(`V2_K_MAX),
                .ADDR_W(WEIGHT_ADDR_W),
                .USE_BRAM_IP(`V2_USE_BRAM_IP)
            ) u_bram_sdp_128 (
                .clk(clk),
                .wr_en(bank_write),
                .wr_addr(weight_write_row[WEIGHT_ADDR_W-1:0]),
                .wr_data(load_data),
                .wr_strb(load_strb),
                .rd_en(weight_read_enable),
                .rd_addr(weight_k_abs),
                .rd_data(weight_read[128*weight_bank +: 128])
            );
        end
    endgenerate

    reg [`V2_W_REQ_W-1:0] weight_read_meta_q;
    reg                    weight_read_valid_q;
    reg [1:0]              weight_read_slot_q;
    reg [`V2_W_RSP_BITS(WEIGHT_W)-1:0] weight_response_q [0:WEIGHT_DEPTH-1];
    reg [WEIGHT_DEPTH-1:0] weight_response_valid_q;
    reg [1:0]              weight_head_q;
    reg [1:0]              weight_tail_q;
    reg [2:0]              weight_reserved_q;

    assign w_req_ready   = !rst && (weight_reserved_q < 3'd4);
    assign w_rsp_valid   = !rst && weight_response_valid_q[weight_head_q];
    assign w_rsp_payload = weight_response_q[weight_head_q];
    wire w_req_fire = w_req_valid && w_req_ready;
    wire w_rsp_fire = w_rsp_valid && w_rsp_ready;
    assign weight_read_enable = w_req_fire && weight_addr_valid;

    always @(posedge clk) begin
        if (rst) begin
            weight_read_valid_q     <= 1'b0;
            weight_response_valid_q <= {WEIGHT_DEPTH{1'b0}};
            weight_head_q           <= 2'd0;
            weight_tail_q           <= 2'd0;
            weight_reserved_q       <= 3'd0;
        end else begin
            weight_read_valid_q <= w_req_fire;
            if (w_req_fire) begin
                weight_read_meta_q    <= w_req_payload;
                weight_read_slot_q    <= weight_tail_q;
                weight_tail_q         <= weight_tail_q + 2'd1;
            end
            if (weight_read_valid_q) begin
                weight_response_q[weight_read_slot_q]       <= {weight_read[WEIGHT_W*`V2_C-1:0], weight_read_meta_q};
                weight_response_valid_q[weight_read_slot_q] <= 1'b1;
            end
            if (w_rsp_fire) begin
                weight_response_valid_q[weight_head_q] <= 1'b0;
                weight_head_q                         <= weight_head_q + 2'd1;
            end
            case ({w_req_fire, w_rsp_fire})
                2'b10: weight_reserved_q <= weight_reserved_q + 3'd1;
                2'b01: weight_reserved_q <= weight_reserved_q - 3'd1;
                default: weight_reserved_q <= weight_reserved_q;
            endcase
        end
    end

`ifndef SYNTHESIS
    initial begin
        if ((ACT_DEPTH != 2) || (WEIGHT_DEPTH != 4))
            $fatal(1, "operand_store: v1 requires ACT=2 and WEIGHT=4 response credits");
        if ((ACT_BG_WORDS > 32'd65536) || (ACT_SIGN_WORDS > 32'd65536) ||
            (WEIGHT_WORDS > 32'd65536) || (QPARAM_WORDS > 32'd65536))
            $fatal(1, "operand_store: region capacity exceeds the 16-bit word address");
    end

    always @(posedge clk) begin
        if (!rst) begin
            if (act_req_fire && !act_addr_valid)
                $fatal(1, "operand_store: activation request exceeds the profile");
            if (w_req_fire && !weight_addr_valid)
                $fatal(1, "operand_store: weight request exceeds the profile");
            if ((act_reserved_q > 2'd2) || (weight_reserved_q > 3'd4))
                $fatal(1, "operand_store: response credit overflow");
            if (act_read_valid_q && act_response_valid_q[act_read_slot_q])
                $fatal(1, "operand_store: activation return overwrites an unread response");
            if (weight_read_valid_q && weight_response_valid_q[weight_read_slot_q])
                $fatal(1, "operand_store: weight return overwrites an unread response");
            if (act_rsp_fire && (act_reserved_q == 2'd0))
                $fatal(1, "operand_store: activation response credit underflow");
            if (w_rsp_fire && (weight_reserved_q == 3'd0))
                $fatal(1, "operand_store: weight response credit underflow");
        end
    end
`endif

endmodule

`default_nettype wire

