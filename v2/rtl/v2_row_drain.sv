// File / 文件: v2_row_drain.sv | Author: wolf111108
// EN: Drain P rows per column group, bottom first. Each accepted input shifts
//     only that group of columns and reserves space for its converted vector.
// CN: 每组列从底行起连续输出 P 行，每次输入握手只移动本组 PE 并预留输出空间。
`timescale 1ns/1ps
`default_nettype none

module v2_row_drain #(
    parameter integer P = 8,
    parameter integer C = 256,
    parameter integer LANES = 32,
    parameter integer ROW_W = (P > 1) ? $clog2(P) : 1,
    parameter integer COL_W = (C > 1) ? $clog2(C) : 1,
    parameter integer GROUP_W = (C > LANES) ? $clog2((C+LANES-1)/LANES) : 1
) (
    input  wire                   clk,
    input  wire                   rst,
    input  wire                   start,
    input  wire                   cfg_we,
    input  wire [COL_W-1:0]       cfg_col,
    input  wire signed [6:0]      cfg_exp,
    output wire                   reserve,      // Reserve a FIFO slot for next edge's shift.
    output reg  [GROUP_W-1:0]     reserve_group,
    output wire                   read_en,
    output reg  [GROUP_W-1:0]     read_group,
    input  wire [LANES*32-1:0]    read_sums, // Combinational bottom-row mux outputs.
    output wire                   row_shift,
    output wire                   out_valid,
    input  wire                   out_ready,
    output reg  [ROW_W-1:0]       out_row,   // Original logical row.
    output wire [COL_W-1:0]       out_col,   // Column of lane zero.
    output wire [LANES-1:0]       out_mask,
    output wire [LANES*32-1:0]    out_acc,   // Lane zero in bits [31:0].
    output wire [LANES*32-1:0]    out_fp32,
    output wire                   out_last,
    output wire                   last_queued   // FIFO front is the last beat, before reset gating.
);
    localparam integer GROUPS = (C+LANES-1)/LANES;
    localparam [GROUP_W-1:0] LAST_GROUP = GROUP_W'(GROUPS-1);

    // One mux register, four converter stages and one FIFO enqueue stage.
    // Eight reservations sustain one vector per clock across group boundaries.
    localparam integer BEATS = P * GROUPS;
    localparam integer PTR_W = (BEATS >= 8) ? 3 : (BEATS > 2) ? $clog2(BEATS) : 1;
    localparam integer DEPTH = 1 << PTR_W;
    reg [PTR_W:0] pending_q;
    reg [PTR_W:0] wr_ptr_q, rd_ptr_q;
    reg reserving_q, offer_q, room_q, read_valid_q;
    localparam [ROW_W-1:0] BOTTOM_ROW = ROW_W'(P-1);
    reg [ROW_W-1:0] reserve_row_q;
    reg [ROW_W-1:0] issue_row_q;
    reg [GROUP_W-1:0] emit_group_q;

    // Separate the synchronous control and FIFO-pointer reset loads from
    // the lane scale writes and combinational ready/valid paths.
    wire control_rst, pointer_rst, converter_rst;
`ifdef V2_BARE_L64_WRITE_BUFFERS
    mm_tile_input_delay #(.STAGES(4)) u_control_reset (.din(rst), .dout(control_rst));
    mm_tile_input_delay u_converter_reset (.din(rst), .dout(converter_rst));
    mm_tile_input_delay u_pointer_reset (.din(rst), .dout(pointer_rst));
`else
    assign control_rst = rst;
    assign pointer_rst = rst;
    assign converter_rst = rst;
`endif

    // Dispatch from the drain command edge, then one beat per free slot.
    // The column-local shift FFs, lane capture enables and execution metadata
    // sample the same reservation. A later stall cannot revoke its slot.
    wire begin_drain = start && !reserving_q && pending_q == 0;
    wire offer = begin_drain || reserving_q;
    wire room = !pending_q[PTR_W];
    assign reserve = !rst && offer && room;
    wire pe_valid = offer_q && !rst;
    wire dequant_ready = room_q;
    assign read_en = pe_valid && dequant_ready;
    assign row_shift = read_en;
    wire load_scale = read_en && (issue_row_q == BOTTOM_ROW);

    wire nonempty = (wr_ptr_q != rd_ptr_q);
    assign out_valid = !rst && nonempty;
    wire pop = out_valid && out_ready;
    wire last_group_out = (emit_group_q == LAST_GROUP);
    assign last_queued = nonempty && last_group_out && (out_row == 0);
    assign out_last = !rst && last_queued;
    assign out_col = COL_W'(emit_group_q);

    // The reservation cursor wraps to group 0/bottom at the final dispatch.
    // The output cursor advances only when the consumer accepts a result.
    always @(posedge clk) begin
        if (control_rst) begin
            reserving_q <= 1'b0;
            offer_q <= 1'b0;
            room_q <= 1'b0;
            read_valid_q <= 1'b0;
            pending_q <= '0;
            reserve_group <= '0;
            reserve_row_q <= BOTTOM_ROW;
            read_group <= '0;
            issue_row_q <= BOTTOM_ROW;
            emit_group_q <= '0;
            out_row <= BOTTOM_ROW;
        end else begin
            offer_q <= offer;
            room_q <= room;
            read_group <= reserve_group;
            issue_row_q <= reserve_row_q;
            read_valid_q <= offer_q && dequant_ready; // Reset is handled above.
            if (begin_drain) begin
                emit_group_q <= '0;
                out_row <= BOTTOM_ROW;
            end
            if (reserve) begin
                reserving_q <= !(reserve_row_q == 0 && reserve_group == LAST_GROUP);
                if (reserve_row_q != 0) begin
                    reserve_row_q <= reserve_row_q - 1'b1;
                end else begin
                    reserve_row_q <= BOTTOM_ROW;
                    reserve_group <= (reserve_group == LAST_GROUP) ? '0 : reserve_group + 1'b1;
                end
            end
            if (pop) begin
                if (out_row != 0) begin
                    out_row <= out_row - 1'b1;
                end else begin
                    out_row <= BOTTOM_ROW;
                    if (!last_group_out)
                        emit_group_q <= emit_group_q + 1'b1;
                end
            end
            case ({reserve, pop})
                2'b10: pending_q <= pending_q + 1'b1;
                2'b01: pending_q <= pending_q - 1'b1;
                default: ; // Reservations include all reads in flight.
            endcase
        end
    end

    // Lane j owns the contiguous block starting at column j*GROUPS.
    wire [GROUP_W-1:0] cfg_group = GROUP_W'(cfg_col % GROUPS);
    localparam integer LANE_W = (LANES > 1) ? $clog2(LANES) : 1;
    wire [LANE_W-1:0] cfg_lane = LANE_W'(cfg_col / GROUPS);
    wire [LANES-1:0] converted_valid;
    wire push = converted_valid[0]; // Every lane shares read_valid_q and rst.

    // Separate local copies isolate RAM write data from same-cycle forwarding.
    wire [LANE_W-1:0] forward_lane [0:(LANES+7)/8-1];
    wire [6:0] forward_exp [0:(LANES+7)/8-1];
    wire [6:0] scale_write_exp [0:(LANES+7)/8-1];
    wire [GROUP_W-1:0] scale_write_address [0:(LANES+7)/8-1];
    for (genvar block_idx=0; block_idx<(LANES+7)/8; block_idx=block_idx+1) begin : g_write_addr_block
`ifdef V2_BARE_L64_WRITE_BUFFERS
        // In L64 each lane owns four channels, so lane bits 1 and 2
        // correspond to cfg_col[3:4] in the forwarding select.
        for (genvar bit_idx=0; bit_idx<LANE_W; bit_idx=bit_idx+1) begin : g_forward_lane_bit
            if (bit_idx == 1 || bit_idx == 2) begin : g_buffer
                (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_lane_buffer (
                    .I0(cfg_lane[bit_idx]), .O(forward_lane[block_idx][bit_idx])
                );
            end else begin : g_direct
                assign forward_lane[block_idx][bit_idx] = cfg_lane[bit_idx];
            end
        end
        for (genvar b=0; b<7; b=b+1) begin : g_exp_bit
            (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_forward_buffer (
                .I0(cfg_exp[b]), .O(forward_exp[block_idx][b])
            );
            (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_exp_buffer (
                .I0(cfg_exp[b]), .O(scale_write_exp[block_idx][b])
            );
        end
        for (genvar addr_bit=0; addr_bit<GROUP_W; addr_bit=addr_bit+1) begin : g_write_addr_bit
            (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_addr_buffer (
                .I0(cfg_group[addr_bit]), .O(scale_write_address[block_idx][addr_bit])
            );
        end
`else
        assign forward_lane[block_idx] = cfg_lane;
        assign forward_exp[block_idx] = cfg_exp;
        assign scale_write_exp[block_idx] = cfg_exp;
        assign scale_write_address[block_idx] = cfg_group;
`endif
    end

    genvar lane;
    generate for (lane = 0; lane < LANES; lane = lane + 1) begin : g_lane
        localparam integer CHANNELS_LEFT = C - lane*GROUPS;
        if (CHANNELS_LEFT >= GROUPS) begin : g_full_lane
            assign out_mask[lane] = 1'b1;
        end else if (CHANNELS_LEFT > 0) begin : g_partial_lane
            assign out_mask[lane] = emit_group_q < GROUP_W'(CHANNELS_LEFT);
        end else begin : g_unused_lane
            assign out_mask[lane] = 1'b0;
        end

        reg signed [6:0] scales [0:GROUPS-1];
        wire write_lane = !rst && cfg_we && (cfg_col < C) && (cfg_lane == LANE_W'(lane));
        wire forward_hit = !rst && cfg_we && (cfg_col < C) &&
                           (forward_lane[lane/8] == LANE_W'(lane)) && (cfg_group == read_group);
        reg signed [6:0] exp_q;
        reg signed [31:0] sum_q;
        // One local enable per 32-bit lane keeps the credit check off the
        // wide bank of bottom-row capture FFs and gates idle data transitions.
        wire sample_q;
        (* keep = "true", DONT_TOUCH = "yes" *) v2_drain_enable_ff u_sample (
            .clk(clk), .enable_d(reserve), .enable_q(sample_q)
        );
        always @(posedge clk) begin
            if (write_lane)
                scales[scale_write_address[lane/8]] <= scale_write_exp[lane/8];
            // Sample this column's exponent once, alongside the first row.
            // A colliding config write takes effect immediately. The exponent
            // stays in exp_q until the first accepted row of the next group.
            if (load_scale)
                exp_q <= forward_hit ? forward_exp[lane/8] : scales[read_group];
            if (sample_q)
                sum_q <= read_sums[lane*32 +: 32];
        end

        wire [31:0] acc, fp32;
        v2_dequant #(.TAG_W(1)) u_dequant (
            .clk(clk), .rst(converter_rst), .in_valid(read_valid_q),
            .in_acc(sum_q), .in_exp(exp_q), .in_tag(1'b0),
            .out_valid(converted_valid[lane]), .out_acc(acc), .out_fp32(fp32), .out_tag()
        );
        reg [63:0] fifo [0:DEPTH-1];
        always @(posedge clk) begin
            if (push)
                fifo[wr_ptr_q[PTR_W-1:0]] <= {acc, fp32};
        end
        assign {out_acc[lane*32 +: 32], out_fp32[lane*32 +: 32]} =
            out_mask[lane] ? fifo[rd_ptr_q[PTR_W-1:0]] : 64'b0;
    end endgenerate

    always @(posedge clk) begin
        if (pointer_rst) begin
            wr_ptr_q <= '0;
            rd_ptr_q <= '0;
        end else begin
            if (push)
                wr_ptr_q <= wr_ptr_q + 1'b1;
            if (pop)
                rd_ptr_q <= rd_ptr_q + 1'b1;
        end
    end
endmodule

`default_nettype wire
