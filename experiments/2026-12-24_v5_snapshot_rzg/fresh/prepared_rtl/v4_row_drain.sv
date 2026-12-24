// =====================================================================
// File: v4/rtl/v4_row_drain.sv
// EN: Lightweight 64-lane bottom-row vertical-shift drain for v4 full-integer
//     pipeline. Removes the 64x FP32 v2_dequant converters and outputs raw
//     64 x signed PLANE_W-bit single-plane partial sums directly to v4_psum_accum_requant.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module v4_row_drain #(
    parameter integer P = 10,
    parameter integer C = 256,
    parameter integer LANES = 64,
    parameter integer PLANE_W = 12,
    parameter integer ROW_W = (P > 1) ? $clog2(P) : 1,
    parameter integer GROUP_W = (C > LANES) ? $clog2((C + LANES - 1) / LANES) : 1
) (
    input  wire                    clk,
    input  wire                    rst,
    input  wire                    start,
    output wire                    reserve,
    output reg  [GROUP_W-1:0]      reserve_group,
    output wire                    read_en,
    output reg  [GROUP_W-1:0]      read_group,
    input  wire [LANES*PLANE_W-1:0]     read_sums,      // Bottom-row mux outputs from v4_pe_array.
    output wire                    row_shift,
    output wire                    out_valid,
    input  wire                    out_ready,
    output reg  [ROW_W-1:0]        out_row,        // Original logical row (P-1 down to 0).
    output wire [GROUP_W-1:0]      out_group,      // Column group (0..GROUPS-1).
    output wire [LANES-1:0]        out_mask,
    output wire [LANES*PLANE_W-1:0]     out_plane_vec,  // 64 x signed PLANE_W-bit plane partial sums.
    output wire                    out_last,
    output wire                    last_queued
);
    localparam integer GROUPS = (C + LANES - 1) / LANES;
    localparam [GROUP_W-1:0] LAST_GROUP = GROUP_W'(GROUPS - 1);
    localparam [ROW_W-1:0] BOTTOM_ROW = ROW_W'(P - 1);
    localparam integer BEATS = P * GROUPS;
    localparam integer PTR_W = (BEATS >= 8) ? 3 : (BEATS > 2) ? $clog2(BEATS) : 1;
    localparam integer DEPTH = 1 << PTR_W;

    reg [PTR_W:0] pending_q;
    (* max_fanout = 64 *) reg [PTR_W:0] wr_ptr_q;
    reg [PTR_W:0] rd_ptr_q;
    reg reserving_q, offer_q, room_q, read_valid_q;
    reg [ROW_W-1:0] reserve_row_q;
    reg [GROUP_W-1:0] emit_group_q;

    wire begin_drain = start && !reserving_q && (pending_q == 0);
    wire offer = begin_drain || reserving_q;
    wire room = !pending_q[PTR_W];
    assign reserve = !rst && offer && room;

    wire pe_valid = offer_q && !rst;
    assign read_en = pe_valid && room_q;
    assign row_shift = read_en;

    wire push = !rst && read_valid_q;
    wire nonempty = (wr_ptr_q != rd_ptr_q);
    assign out_valid = !rst && nonempty;
    wire pop = out_valid && out_ready;

    wire last_group_out = (emit_group_q == LAST_GROUP);
    assign last_queued = nonempty && last_group_out && (out_row == 0);
    assign out_last = !rst && last_queued;
    assign out_group = emit_group_q;

    // Control FSM (preserves exact reservation timing of v2_row_drain)
    always @(posedge clk) begin
        if (rst) begin
            reserving_q <= 1'b0;
            offer_q <= 1'b0;
            room_q <= 1'b0;
            read_valid_q <= 1'b0;
            pending_q <= '0;
            reserve_row_q <= BOTTOM_ROW;
            reserve_group <= '0;
            read_group <= '0;
            out_row <= BOTTOM_ROW;
            emit_group_q <= '0;
            wr_ptr_q <= '0;
            rd_ptr_q <= '0;
        end else begin
            offer_q <= offer;
            room_q <= room;
            read_valid_q <= read_en;
            if (reserve)
                read_group <= reserve_group;

            if (reserve) begin
                if (reserve_row_q == 0) begin
                    reserve_row_q <= BOTTOM_ROW;
                    if (reserve_group == LAST_GROUP) begin
                        reserve_group <= '0;
                        reserving_q <= 1'b0;
                    end else begin
                        reserve_group <= reserve_group + 1'b1;
                        reserving_q <= 1'b1;
                    end
                end else begin
                    reserve_row_q <= reserve_row_q - 1'b1;
                    reserving_q <= 1'b1;
                end
            end else if (begin_drain) begin
                reserving_q <= 1'b1;
            end

            case ({reserve, pop})
                2'b10: pending_q <= pending_q + 1'b1;
                2'b01: pending_q <= pending_q - 1'b1;
                default: ;
            endcase

            if (pop) begin
                if (out_row == 0) begin
                    out_row <= BOTTOM_ROW;
                    emit_group_q <= last_group_out ? '0 : (emit_group_q + 1'b1);
                end else begin
                    out_row <= out_row - 1'b1;
                end
            end

            if (push)
                wr_ptr_q <= wr_ptr_q + 1'b1;
            if (pop)
                rd_ptr_q <= rd_ptr_q + 1'b1;
        end
    end

    // Independent read-address drivers for each four-lane FIFO slice.
    // Advance only on transfer, including when an output stall clears.
    wire [PTR_W-1:0] local_rd [0:(LANES+3)/4-1];
    for (genvar slice=0; slice<(LANES+3)/4; slice=slice+1) begin : g_fifo_address
        (* dont_touch = "true" *) reg [PTR_W-1:0] ptr;
        always @(posedge clk)
            if (rst) ptr <= 0;
            else if (pop) ptr <= ptr+1'b1;
        assign local_rd[slice] = ptr;
    end

    // 64-lane PLANE_W-bit capture + compact 8-deep FIFO (0 FP32 dequantizers)
    genvar lane;
    generate
        for (lane = 0; lane < LANES; lane = lane + 1) begin : g_lane
            localparam integer CHANNELS_LEFT = C - lane * GROUPS;
            if (CHANNELS_LEFT >= GROUPS) begin : g_full_lane
                assign out_mask[lane] = 1'b1;
            end else if (CHANNELS_LEFT > 0) begin : g_partial_lane
                assign out_mask[lane] = emit_group_q < GROUP_W'(CHANNELS_LEFT);
            end else begin : g_unused_lane
                assign out_mask[lane] = 1'b0;
            end

            reg signed [PLANE_W-1:0] sum_q;
            reg [PLANE_W-1:0] fifo [0:DEPTH-1];
            always @(posedge clk) begin
                if (read_en)
                    sum_q <= read_sums[lane*PLANE_W +: PLANE_W];
                if (push)
                    fifo[wr_ptr_q[PTR_W-1:0]] <= sum_q;
            end
            assign out_plane_vec[lane*PLANE_W +: PLANE_W] =
                out_mask[lane] ? fifo[local_rd[lane/4]] : '0;
        end
    endgenerate
endmodule

`default_nettype wire
