// =====================================================================
// File / 文件: v2_gemm_core.sv
// Author: wolf111108 | Contact / 联系: github.com/wolf111108/chipds/issues
// Revision / 版本: 1.0, 2026-11-23
// EN: One selected A8 digit plane times W4 per compute. Row drain supports
//     weighted accumulation across planes and K tiles, then channel-major readout.
// CN: 每个命令计算一个平面。并行模式按命令位权累加，完成后按通道从底行连续排出各 token。
// Soft16 defaults to the 10-token, 256-channel Expert tile (K_MAX=768).
// The scalar smoke profile defaults to P=2, C=16, K_MAX=64. P must be even.
// 参数为 token 数、输出通道数与每个 bank 的有效 K 深度。
// See v2/docs/INTERFACE.md for ownership, bit order and cycle timing.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module v2_gemm_core #(
`ifdef V2_SOFT16_PLANE
    parameter integer P = 10,
    parameter integer C = 256,
    parameter integer K_MAX = 768,
    parameter integer ROW_DRAIN_LANES = 64,
    parameter integer RESIDENT_TILES = 2,
`else
    parameter integer P = 2,
    parameter integer C = 16,
    parameter integer K_MAX = 64,
    parameter integer ROW_DRAIN_LANES = 0, // 0/1: legacy scalar; >=2: channel-major.
    parameter integer RESIDENT_TILES = 0,
`endif
    parameter bit IA_WINDOW_WRITE = 0, // One aligned 16-K word per IA write when enabled.
    localparam integer HALF_BUFFERS = RESIDENT_TILES == 2,
    localparam integer A_ADDR_W = HALF_BUFFERS ? 14 : ((K_MAX > 1) ? $clog2(K_MAX) : 1),
    localparam integer W_ADDR_W = HALF_BUFFERS ? 12 : ((K_MAX > 1) ? $clog2(K_MAX) : 1),
    localparam integer A_BANK_W = RESIDENT_TILES == 1 ? 3 : 1,
    localparam integer W_BANK_W = RESIDENT_TILES == 1 ? 5 : 1,
    localparam integer PAIR_W = HALF_BUFFERS ? 24 : RESIDENT_TILES ? A_BANK_W+W_BANK_W : 1,
    localparam integer OUT_LANES = (ROW_DRAIN_LANES > 1) ? ROW_DRAIN_LANES : 1,
    localparam integer GROUPS = (C + OUT_LANES - 1) / OUT_LANES,
    localparam integer GROUP_W = (GROUPS > 1) ? $clog2(GROUPS) : 1,
    localparam integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1,
    localparam integer ROW_W = (P > 1) ? $clog2(P) : 1,
    localparam integer COL_W = (C > 1) ? $clog2(C) : 1
) (
    input  wire                    clk,         // Common rising edge.
    input  wire                    rst,         // Synchronous active high.
    input  wire                    act_we,      // Write one K position or one aligned window.
    input  wire [A_BANK_W-1:0] act_bank,    // Host-owned destination bank.
    input  wire [A_ADDR_W-1:0]         act_addr,    // K coordinate within bank.
    input  wire [(IA_WINDOW_WRITE ? 16 : 1)*8*P-1:0]          act_data, // K-major, token 0 in low byte.
    input  wire                    weight_we,   // Write C signed W4 nibbles.
    input  wire [W_BANK_W-1:0] weight_bank, // Independent host write bank.
    input  wire [W_ADDR_W-1:0]         weight_addr, // K coordinate within bank.
    input  wire [4*C-1:0]          weight_data, // Low nibble is output column 0.
    input  wire                    cfg_we,      // Write exponent before drain.
    input  wire [COL_W-1:0]        cfg_col,     // Output column to configure.
    input  wire signed [6:0]       cfg_exp,     // PoT exponent of this column.
    input  wire                    compute,     // Command sampled when ready.
    input  wire [PAIR_W-1:0] compute_bank,// Legacy bank or {weight_slot, act_slot} in resident mode.
    input  wire                    first_tile,  // Clear ACC before this K tile.
    input  wire [1:0]              digit_plane, // Selected A8 digit, 0=LSB; sampled on compute.
    input  wire [K_AW-1:0]         k_last,      // Last K address, inclusive.
    input  wire                    skip_enable, // Enable shared-zero skipping.
    input  wire                    drain,       // Pulse when ready to read ACC.
    output wire                    cmd_ready,   // Accept one compute or drain.
    output reg                     compute_done,// Pulse after the last ACC write.
    output reg                     drain_done,  // Pulse after last output transfer.
    output wire                    issue_valid, // One K of the selected plane accepted by PE.
    output wire                    out_valid,   // Output holds until accepted.
    input  wire                    out_ready,   // High to accept a valid beat.
    output wire [ROW_W-1:0]        out_row,     // Original logical token coordinate.
    output wire [COL_W-1:0]        out_col,     // Lane 0 column; vector lane j adds j*ceil(C/OUT_LANES).
    output wire signed [31:0]      out_acc,     // Signed pre-scale ACC for lane zero.
    output wire [31:0]             out_fp32,    // Dequantized IEEE 754 bits.
    output wire                    out_last,    // Final beat of the tile.
    input  wire [1:0]              weight_code, // New row mode: multiply products by 4^code.
    output wire [OUT_LANES-1:0]    out_lane_mask,
    output wire [32*OUT_LANES-1:0] out_acc_vec,
    output wire [32*OUT_LANES-1:0] out_fp32_vec
);
    localparam [1:0] ST_IDLE = 2'd0;
    localparam [1:0] ST_ISSUE = 2'd1;
    localparam [1:0] ST_TAIL = 2'd2;
    localparam [1:0] ST_DRAIN = 2'd3;
    wire state_rst;
`ifdef V2_BARE_L64_WRITE_BUFFERS
    mm_tile_input_delay u_state_reset (.din(rst), .dout(state_rst));
`else
    assign state_rst = rst;
`endif
    reg [1:0] core_cs;
    reg [1:0] core_ns;
    wire frontend_done;
    wire pipe_busy;
    wire unused_retire; // Final update is included in pipe_busy.
    wire command_available;
    assign cmd_ready = !rst && command_available;
    wire compute_start = cmd_ready && compute;
    wire drain_start = cmd_ready && drain;
    // Register the command decode before distributing it to PE clusters.
    // The two clear stages complete before even the first legal product.
    reg clear_acc_q;
    always @(posedge clk)
`ifdef V2_SOFT16_PLANE
        clear_acc_q <= compute_start; // every command starts an independent plane
`else
        clear_acc_q <= compute_start && first_tile;
`endif
    reg [1:0] weight_code_q;
    always @(posedge clk) begin
        if (rst)
            weight_code_q <= 2'b0;
        else if (compute_start)
            weight_code_q <= weight_code;
    end
    wire last_transfer = out_valid && out_ready && out_last;
    wire last_queued;
`ifdef V2_ACC_SNAPSHOT
    // The compute FSM owns A. The output FSM owns B until its last handshake.
    wire drain_active, owner_ready;
`ifdef V2_BARE_L64_WRITE_BUFFERS
    // This short min-delay branch serves only the ownership FF. The FIFO
    // and the external handshake continue to use out_ready on the same edge.
    mm_tile_input_delay #(.STAGES(4)) u_owner_ready (.din(out_ready), .dout(owner_ready));
`else
    assign owner_ready = out_ready;
`endif
    wire owner_done = last_queued && owner_ready;
    wire next_active = !owner_done && (drain_active || (command_available && drain));
`ifdef V2_BARE_L64_WRITE_BUFFERS
    // Use the synchronous R pin so the reset path bypasses the handshake LUT.
    (* DONT_TOUCH = "yes" *) FDRE #(.INIT(1'b0)) u_drain_active (
        .C(clk), .CE(1'b1), .R(state_rst), .D(next_active), .Q(drain_active)
    );
`else
    reg active_q;
    always @(posedge clk)
        if (state_rst) active_q <= 1'b0;
        else           active_q <= next_active;
    assign drain_active = active_q;
`endif
    localparam bit OVERLAP_DRAIN = 1;
    // Stage drain_start before broadcasting snapshot across the PE array;
    // clear_e5 reaches A three edges after any following compute_start.
    reg drain_start_q, drain_start_q2;
    always @(posedge clk) begin
        if (state_rst) begin
            drain_start_q <= 1'b0;
            drain_start_q2 <= 1'b0;
        end else begin
            drain_start_q <= drain_start;
            drain_start_q2 <= drain_start_q;
        end
    end
    wire row_drain_start = drain_start_q2;
    if (ROW_DRAIN_LANES < 2) initial $fatal(1,"snapshot requires vector drain");
`ifndef V2_SOFT16_PLANE
    initial $fatal(1,"snapshot requires V2_SOFT16_PLANE");
`endif
`else
    wire drain_active = core_cs == ST_DRAIN;
    wire row_drain_start = drain_start;
    localparam bit OVERLAP_DRAIN = 0;
`endif
`ifdef V2_SOFT16_PLANE
    // One accepted compute owns the partials until its drain is accepted.
    reg partial_pending;
`ifdef V2_BARE_L64_WRITE_BUFFERS
    // Only the ownership FF uses these command branches. Both commands asserted
    // together are rejected by cmd_ready, so ownership holds in that case.
    wire pending_compute, pending_drain;
    mm_tile_input_delay u_pending_drain (.din(drain), .dout(pending_drain));
    mm_tile_input_delay u_pending_compute (.din(compute), .dout(pending_compute));
    always @(posedge clk) begin
        if (state_rst)
            partial_pending <= 1'b0;
        else if (core_cs == ST_IDLE && (pending_compute ^ pending_drain) &&
                 !(OVERLAP_DRAIN && pending_drain && drain_active))
            partial_pending <= pending_compute;
    end
`else
    always @(posedge clk) begin
        if (rst || drain_start)
            partial_pending <= 1'b0;
        else if (compute_start)
            partial_pending <= 1'b1;
    end
`endif
    assign command_available = (core_cs == ST_IDLE) &&
                       !(compute && partial_pending) && !(drain && !partial_pending) &&
                       !(OVERLAP_DRAIN && drain && drain_active);
`else
    assign command_available = core_cs == ST_IDLE;
`endif

    // ISSUE covers A reads and group emission; TAIL waits for PE commits.
    // A zero tile also produces frontend_done even with zero PE issues.
    always @(*) begin
        core_ns = core_cs;
        case (core_cs)
            ST_IDLE: begin
                if (compute_start)
                    core_ns = ST_ISSUE;
                if (drain_start && !OVERLAP_DRAIN)
                    core_ns = ST_DRAIN;
            end
            ST_ISSUE: begin
                if (frontend_done)
                    core_ns = ST_TAIL;
            end
            ST_TAIL: begin
                if (!pipe_busy)
                    core_ns = ST_IDLE;
            end
            ST_DRAIN: begin
                if (last_transfer)
                    core_ns = ST_IDLE;
            end
        endcase
    end

    always @(posedge clk) begin
        if (state_rst) begin
            core_cs <= ST_IDLE;
            compute_done <= 1'b0;
            drain_done <= 1'b0;
        end else begin
            core_cs <= core_ns;
            compute_done <= (core_cs == ST_TAIL) && !pipe_busy;
            drain_done <= drain_active && last_transfer;
        end
    end

    wire [3*P-1:0] issue_digit;
    wire [P-1:0] issue_sign;
    wire [1:0] unused_issue_plane; // Frontend observation; PE consumes the selected digits.
    wire [4*C-1:0] issue_weight;
`ifdef V2_ROW_ZERO_GATE
    localparam integer PAIR_CE_W = ((P/2 > 0) ? (P/2) : 1) * ((C + 23) / 24);
    wire [PAIR_CE_W-1:0] issue_pair_ce;
    wire [P-1:0] issue_row_valid;
`endif
    mm_tile_frontend #(.P(P), .C(C), .K_MAX(K_MAX), .RESIDENT_TILES(RESIDENT_TILES),
                       .IA_WINDOW_WRITE(IA_WINDOW_WRITE)) u_mm_tile_frontend (
        .clk(clk),
        .rst(rst),
        .act_we(act_we),
        .act_bank(act_bank),
        .act_addr(act_addr),
        .act_data(act_data),
        .weight_we(weight_we),
        .weight_bank(weight_bank),
        .weight_addr(weight_addr),
        .weight_data(weight_data),
        .start(compute_start),
        .run_bank(compute_bank),
        .k_last(k_last),
        .digit_plane(digit_plane),
        .skip_enable(skip_enable),
        .issue_valid(issue_valid),
        .issue_digit(issue_digit),
        .issue_sign(issue_sign),
        .issue_plane(unused_issue_plane),
        .issue_weight(issue_weight),
`ifdef V2_ROW_ZERO_GATE
        .issue_pair_ce(issue_pair_ce),
        .issue_row_valid(issue_row_valid),
`endif
        .frontend_done(frontend_done)
    );

    wire [ROW_W-1:0] read_row;
    wire [COL_W-1:0] read_col;
    wire signed [31:0] read_sum;
    wire row_shift; // PE-to-dequant acceptance; only the selected columns advance.
    wire shift_reserve;
    wire [GROUP_W-1:0] reserve_group;
    wire [GROUP_W-1:0] drain_group;
    wire [OUT_LANES*32-1:0] drain_sums;
    v2_pe_array #(.P(P), .C(C), .DRAIN_LANES(OUT_LANES),
`ifdef V2_ROW_ZERO_GATE
                  .PRE_REG_PAIR_CE(1'b1),
`endif
                  .LOCAL_E4_VALID(IA_WINDOW_WRITE && ROW_DRAIN_LANES > 1)) u_v2_pe_array (
        .clk(clk),
        .rst(rst),
        .acc_clear(clear_acc_q),
        .issue_valid(issue_valid),
        .issue_digit(issue_digit),
        .issue_sign(issue_sign),
        .issue_weight(issue_weight),
        .issue_weight_code((ROW_DRAIN_LANES > 1) ? weight_code_q : 2'b0),
`ifdef V2_ROW_ZERO_GATE
        .issue_pair_ce(issue_pair_ce),
        .issue_row_valid(issue_row_valid),
`endif
`ifdef V2_ACC_SNAPSHOT
        .snapshot(drain_start_q),
`endif
        .shift_reserve(shift_reserve),
        .reserve_group(reserve_group),
        .drain_group(drain_group),
        .drain_sums(drain_sums),
        .pipe_busy(pipe_busy),
        .retire(unused_retire),
        .read_row(read_row),
        .read_col(read_col),
        .read_sum(read_sum)
    );

    generate
        if (ROW_DRAIN_LANES > 1) begin : g_row_drain
            assign read_row = '0;
            assign read_col = '0;
            assign out_acc = out_acc_vec[31:0];
            assign out_fp32 = out_fp32_vec[31:0];
            v2_row_drain #(.P(P), .C(C), .LANES(OUT_LANES)) u_row_drain (
                .clk(clk), .rst(rst), .start(row_drain_start),
                .cfg_we(cfg_we), .cfg_col(cfg_col), .cfg_exp(cfg_exp),
                .reserve(shift_reserve), .reserve_group(reserve_group),
                .read_en(), .read_group(drain_group), .read_sums(drain_sums),
                .row_shift(row_shift), .out_valid(out_valid), .out_ready(out_ready),
                .out_row(out_row), .out_col(out_col), .out_mask(out_lane_mask),
                .out_acc(out_acc_vec), .out_fp32(out_fp32_vec), .out_last(out_last),
                .last_queued(last_queued)
            );
        end else begin : g_scalar_drain
            assign last_queued = 1'b0;
            assign row_shift = 1'b0;
            assign shift_reserve = 1'b0;
            assign reserve_group = '0;
            assign drain_group = '0;
            assign out_acc_vec = out_acc;
            assign out_fp32_vec = out_fp32;
            assign out_lane_mask = 1'b1;
            v2_result_drain #(.P(P), .C(C)) u_v2_result_drain (
                .clk(clk),
                .rst(rst),
                .start(drain_start),
                .cfg_we(cfg_we),
                .cfg_col(cfg_col),
                .cfg_exp(cfg_exp),
                .read_row(read_row),
                .read_col(read_col),
                .read_sum(read_sum),
                .out_valid(out_valid),
                .out_ready(out_ready),
                .out_row(out_row),
                .out_col(out_col),
                .out_acc(out_acc),
                .out_fp32(out_fp32),
                .out_last(out_last)
            );
        end
    endgenerate
endmodule

`default_nettype wire
