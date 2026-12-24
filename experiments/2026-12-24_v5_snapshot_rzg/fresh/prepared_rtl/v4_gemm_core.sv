// =====================================================================
// File: v4/rtl/v4_gemm_core.sv
// EN: Top-level v4 Full-Integer BG-Sparse GEMM + On-Chip Softmax Core.
//     Dataflow:
//       1) v4_tile_frontend (1 MiB paged W4/KV4 + 320 KiB IA ping-pong BRAM, 16-K BG zero skip)
//       2) v4_pe_array (10x256, 2x3 DSP48E1 packing = 425 DSP, default ACC12 + optional 30,720-bit Snapshot Bank B)
//       3) v4_row_drain (64-lane vertical bottom-row shift drain, 0 FP32 dequantizers)
//       4) v4_psum_accum_requant (64x ACC24 + 7.5 KiB 24-bit Psum BRAM + 64-lane PoT >>n INT8 requant)
//       5) v3_int8_out_buf_softmax (20 KiB Ping-Pong INT8 Output Buffer + Bypass / 16-lane Multiplier-Free Softmax)
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module v4_gemm_core #(
    parameter integer P = 10,
    parameter integer C = 256,
    parameter integer K_MAX = 768,
    parameter integer ROW_DRAIN_LANES = 64,
    parameter integer SM_LANES = 16,
    parameter integer RESIDENT_TILES = 2,
    parameter bit     IA_WINDOW_WRITE = 1,
    parameter integer COL_TILES = 4,
    parameter integer PLANE_W = 12,
    localparam integer HALF_BUFFERS = (RESIDENT_TILES == 2),
    localparam integer A_ADDR_W = HALF_BUFFERS ? 14 : ((K_MAX > 1) ? $clog2(K_MAX) : 1),
    localparam integer W_ADDR_W = HALF_BUFFERS ? 12 : ((K_MAX > 1) ? $clog2(K_MAX) : 1),
    localparam integer A_BANK_W = (RESIDENT_TILES == 1) ? 3 : 1,
    localparam integer W_BANK_W = (RESIDENT_TILES == 1) ? 5 : 1,
    localparam integer PAIR_W = HALF_BUFFERS ? 24 : (RESIDENT_TILES ? (A_BANK_W + W_BANK_W) : 1),
    localparam integer GROUPS = (C + ROW_DRAIN_LANES - 1) / ROW_DRAIN_LANES,
    localparam integer GROUP_W = (GROUPS > 1) ? $clog2(GROUPS) : 1,
    localparam integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1,
    localparam integer ROW_W = (P > 1) ? $clog2(P) : 1,
    localparam integer COL_TILE_W = (COL_TILES > 1) ? $clog2(COL_TILES) : 1
) (
    input  wire                                        clk,
    input  wire                                        rst,

    // Off-chip IA & Weight/KV4 write ports
    input  wire                                        act_we,
    input  wire [A_BANK_W-1:0]                         act_bank,
    input  wire [A_ADDR_W-1:0]                         act_addr,
    input  wire [(IA_WINDOW_WRITE ? 16 : 1)*8*P-1:0]   act_data,
    input  wire                                        weight_we,
    input  wire [W_BANK_W-1:0]                         weight_bank,
    input  wire [W_ADDR_W-1:0]                         weight_addr,
    input  wire [4*C-1:0]                              weight_data,

    // Compute command (single digit plane, clears local ACC before compute)
    input  wire                                        compute,
    input  wire [PAIR_W-1:0]                           compute_bank,
    input  wire [1:0]                                  digit_plane,
    input  wire [K_AW-1:0]                             k_last,
    input  wire                                        skip_enable,

    // Drain command (snapshots local ACC -> Bank B, shifts into 64xACC24 Psum Buffer,
    // and on final_plane streams through 64-lane PoT >>n requantizer -> INT8)
    input  wire                                        drain,
    input  wire [2:0]                                  drain_m,
    input  wire [1:0]                                  drain_plane,
    input  wire                                        drain_first_accum,
    input  wire                                        drain_final_plane,
    input  wire [4:0]                                  drain_pot_shift,
    input  wire [COL_TILE_W-1:0]                       drain_col_tile,
    input  wire                                        drain_softmax_en,

    // Standalone Softmax input, mutually exclusive with GEMM drain.
    input wire score_valid,
    input wire [7:0] score_addr,
    input wire [511:0] score_data,
    // Softmax trigger (pulse after all QK column tiles are written to INT8 Output Buffer)
    input  wire [10:0]                                 cfg_softmax_len,
    input  wire                                        softmax_start,

    // Status
    output wire                                        cmd_ready,
    output reg                                         compute_done,
    output reg                                         drain_done,
    output wire                                        accum_done,
    output wire                                        issue_valid,

    // Linear GEMM bypass output (64 x signed INT8)
    output wire                                        bypass_valid,
    input  wire                                        bypass_ready,
    output wire [ROW_W-1:0]                            bypass_row,
    output wire [GROUP_W-1:0]                          bypass_group,
    output wire [COL_TILE_W-1:0]                       bypass_col_tile,
    output wire [ROW_DRAIN_LANES*8-1:0]                bypass_int8_vec,
    output wire                                        bypass_last,

    // On-chip Softmax output (16 x signed INT8 probabilities in [0, 127])
    output wire                                        sm_out_valid,
    input  wire                                        sm_out_ready,
    output wire [ROW_W-1:0]                            sm_out_row,
    output wire [COL_TILE_W-1:0]                       sm_out_col_tile,
    output wire [GROUP_W-1:0]                          sm_out_group,
    output wire [1:0]                                  sm_out_sub,
    output wire [SM_LANES*8-1:0]                       sm_out_int8_vec,
    output wire [SM_LANES-1:0]                         sm_out_mask,
    output wire                                        sm_out_last,
    output wire                                        sm_done
);
    localparam [1:0] ST_IDLE = 2'd0, ST_ISSUE = 2'd1, ST_TAIL = 2'd2, ST_DRAIN = 2'd3;
`ifdef V2_ACC_SNAPSHOT
    localparam bit OVERLAP_DRAIN = 1'b1;
`else
    localparam bit OVERLAP_DRAIN = 1'b0;
`endif

    reg [1:0] core_cs, core_ns;
    reg       clear_acc_q;
    reg       drain_active_q;
    reg       drain_start_q;
    reg [2:0] d_m_q;

    // Latched drain metadata for active snapshot drain
    reg [1:0]            d_plane_q;
    reg                  d_first_q;
    reg                  d_final_q;
    reg [4:0]            d_shift_q;
    reg [COL_TILE_W-1:0] d_col_tile_q;
    reg                  d_softmax_q;

    wire frontend_raw_done, pipe_busy;
    reg frontend_done;
    wire drain_out_valid, drain_out_ready, drain_out_last, drain_last_queued;
    wire last_transfer = drain_out_valid && drain_out_ready && drain_out_last;

    wire command_available = (core_cs == ST_IDLE) && !(OVERLAP_DRAIN && drain && drain_active_q);
    assign cmd_ready = !rst && command_available;

    wire compute_start = !rst && (core_cs == ST_IDLE) && compute && !drain;
    wire drain_start   = !rst && (core_cs == ST_IDLE) && drain && (!OVERLAP_DRAIN || !drain_active_q);

    always @(*) begin
        core_ns = core_cs;
        case (core_cs)
            ST_IDLE: begin
                if (compute_start)
                    core_ns = ST_ISSUE;
                else if (drain_start && !OVERLAP_DRAIN)
                    core_ns = ST_DRAIN;
            end
            ST_ISSUE: if (frontend_done) core_ns = ST_TAIL;
            ST_TAIL:  if (!pipe_busy)    core_ns = ST_IDLE;
            ST_DRAIN: if (last_transfer) core_ns = ST_IDLE;
            default:  core_ns = ST_IDLE;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            core_cs <= ST_IDLE;
            clear_acc_q <= 1'b0;
            drain_active_q <= 1'b0;
            drain_start_q <= 1'b0;
            compute_done <= 1'b0;
            drain_done <= 1'b0;
            d_plane_q <= 2'd0;
            d_first_q <= 1'b0;
            d_final_q <= 1'b0;
            d_shift_q <= 5'd0;
            d_col_tile_q <= '0;
            d_softmax_q <= 1'b0;
        end else begin
            core_cs <= core_ns;
            clear_acc_q <= compute_start; // Clear local sums on every single-plane compute
            drain_start_q <= drain_start; // Aligns row_drain start with 1-cycle registered snapshot_q
            compute_done <= (core_cs == ST_TAIL) && !pipe_busy;
            drain_done <= drain_active_q && last_transfer;

            if (drain_start) begin
                drain_active_q <= 1'b1;
                d_m_q          <= drain_m;
                d_plane_q      <= drain_plane;
                d_first_q      <= drain_first_accum;
                d_final_q      <= drain_final_plane;
                d_shift_q      <= drain_pot_shift;
                d_col_tile_q   <= drain_col_tile;
                d_softmax_q    <= drain_softmax_en;
            end else if (last_transfer) begin
                drain_active_q <= 1'b0;
            end
        end
    end

    // ---- 1. Frontend: 1 MiB paged W4/KV4 + 320 KiB IA ping-pong BRAMs & 16-K BG zero skip ----
    wire [3*P-1:0] issue_digit;
    wire [P-1:0]   issue_sign;
    wire [1:0]     unused_issue_plane;
    wire [4*C-1:0] issue_weight;
`ifdef V2_ROW_ZERO_GATE
    localparam integer PAIR_CE_W = ((P / 2 > 0) ? (P / 2) : 1) * ((C + 2) / 3);
    wire [PAIR_CE_W-1:0] issue_pair_ce;
    wire [P-1:0]         issue_row_valid;
`endif

    v4_tile_frontend #(
        .P(P), .C(C), .K_MAX(K_MAX),
        .RESIDENT_TILES(RESIDENT_TILES),
        .IA_WINDOW_WRITE(IA_WINDOW_WRITE)
    ) u_frontend (
        .clk(clk), .rst(rst),
        .act_we(act_we), .act_bank(act_bank), .act_addr(act_addr), .act_data(act_data),
        .weight_we(weight_we), .weight_bank(weight_bank), .weight_addr(weight_addr), .weight_data(weight_data),
        .start(compute_start), .run_bank(compute_bank), .k_last(k_last),
        .digit_plane(digit_plane), .skip_enable(skip_enable),
        .issue_valid(issue_valid), .issue_digit(issue_digit), .issue_sign(issue_sign),
        .issue_plane(unused_issue_plane), .issue_weight(issue_weight),
`ifdef V2_ROW_ZERO_GATE
        .issue_pair_ce(issue_pair_ce), .issue_row_valid(issue_row_valid),
`endif
        .frontend_done(frontend_raw_done)
    );

    // ---- 2. 10x256 DSP-Packed PE Array (425 DSP48E1, local ACC + Snapshot Bank B) ----
    wire shift_reserve, row_shift;
    wire [GROUP_W-1:0] reserve_group, drain_group;
    wire [ROW_DRAIN_LANES*PLANE_W-1:0] drain_sums;

    // Register the page mux before the PE sign/magnitude logic. Keep
    // command completion aligned even when the last window is empty.
    reg issue_valid_q;
    (* max_fanout = 48 *) reg [3*P-1:0] issue_digit_q;
    (* max_fanout = 48 *) reg [P-1:0] issue_sign_q;
    reg [4*C-1:0] issue_weight_q;
`ifdef V2_ROW_ZERO_GATE
    (* keep = "true" *) reg [PAIR_CE_W-1:0] issue_pair_ce_q;
    reg [P-1:0] issue_row_valid_q;
`endif
    always @(posedge clk) begin
        issue_valid_q <= !rst && issue_valid;
        frontend_done <= !rst && frontend_raw_done;
        if (issue_valid) begin
            issue_weight_q <= issue_weight;
            issue_digit_q <= issue_digit;
            issue_sign_q <= issue_sign;
        end
`ifdef V2_ROW_ZERO_GATE
        issue_pair_ce_q <= issue_pair_ce;
        issue_row_valid_q <= issue_row_valid;
`endif
    end

    v4_pe_array #(
        .PLANE_W(PLANE_W),
        .P(P), .C(C), .DRAIN_LANES(ROW_DRAIN_LANES),
`ifdef V2_ROW_ZERO_GATE
        .PRE_REG_PAIR_CE(1'b1),
`endif
        .LOCAL_E4_VALID(IA_WINDOW_WRITE && (ROW_DRAIN_LANES > 1))
    ) u_pe_array (
        .clk(clk), .rst(rst),
        .acc_clear(clear_acc_q),
        .issue_valid(issue_valid_q),
        .issue_digit(issue_digit_q),
        .issue_sign(issue_sign_q),
        .issue_weight(issue_weight_q),
`ifdef V2_ROW_ZERO_GATE
        .issue_pair_ce(issue_pair_ce_q),
        .issue_row_valid(issue_row_valid_q),
`endif
`ifdef V2_ACC_SNAPSHOT
        .snapshot(drain_start),
`endif
        .shift_reserve(shift_reserve),
        .reserve_group(reserve_group),
        .drain_group(drain_group),
        .drain_sums(drain_sums),
        .pipe_busy(pipe_busy),
        .retire(),
        .read_row('0),
        .read_col('0),
        .read_sum()
    );

    // ---- 3. Lightweight 64-lane Raw PLANE_W-bit Row-Shift Drain (0 FP32 dequantizers) ----
    wire [ROW_W-1:0]             drain_out_row;
    wire [GROUP_W-1:0]           drain_out_group;
    wire [ROW_DRAIN_LANES*PLANE_W-1:0] drain_out_plane_vec;

    v4_row_drain #(
        .PLANE_W(PLANE_W),
        .P(P), .C(C), .LANES(ROW_DRAIN_LANES)
    ) u_row_drain (
        .clk(clk), .rst(rst),
        .start(OVERLAP_DRAIN ? drain_start_q : drain_start),
        .reserve(shift_reserve),
        .reserve_group(reserve_group),
        .read_en(),
        .read_group(drain_group),
        .read_sums(drain_sums),
        .row_shift(row_shift),
        .out_valid(drain_out_valid),
        .out_ready(drain_out_ready),
        .out_row(drain_out_row),
        .out_group(drain_out_group),
        .out_mask(),
        .out_plane_vec(drain_out_plane_vec),
        .out_last(drain_out_last),
        .last_queued(drain_last_queued)
    );

    // ---- 4. 64x ACC24 + 7.5 KiB 24-bit Psum BRAM (21.5 BRAM36-eq) + 64-lane PoT >>n INT8 Requantizer ----
    wire                         rq_valid, rq_ready, rq_last, rq_softmax_en;
    wire [ROW_W-1:0]             rq_row;
    wire [GROUP_W-1:0]           rq_group;
    wire [COL_TILE_W-1:0]        rq_col_tile;
    wire [ROW_DRAIN_LANES*8-1:0] rq_int8_vec;

    v4_psum_accum_requant #(
        .PLANE_W(PLANE_W),
        .P(P), .C(C), .LANES(ROW_DRAIN_LANES), .COL_TILE_W(COL_TILE_W)
    ) u_psum_accum_requant (
        .clk(clk), .rst(rst),
        .cfg_m(d_m_q), .cfg_plane(d_plane_q),
        .cfg_first_accum(d_first_q),
        .cfg_final_plane(d_final_q),
        .cfg_pot_shift(d_shift_q),
        .cfg_col_tile(d_col_tile_q),
        .cfg_softmax_en(d_softmax_q),
        .in_valid(drain_out_valid),
        .in_ready(drain_out_ready),
        .in_row(drain_out_row),
        .in_group(drain_out_group),
        .in_plane_vec(drain_out_plane_vec),
        .in_last(drain_out_last),
        .out_valid(rq_valid),
        .out_ready(rq_ready),
        .out_row(rq_row),
        .out_group(rq_group),
        .out_col_tile(rq_col_tile),
        .out_softmax_en(rq_softmax_en),
        .out_int8_vec(rq_int8_vec),
        .out_last(rq_last),
        .accum_done(accum_done)
    );

    // ---- 5. 20 KiB INT8 Output Buffer + Softmax Bypass / 16-lane Multiplier-Free Softmax ----
    // Elastic stage isolates the DMA/requant mux from the row-max tree
    // and the reorder RAM. Raw scores are supplied only to an idle bank.
    wire sink_ready;
    reg sink_valid, sink_sm, sink_last;
    reg [ROW_W-1:0] sink_row;
    reg [GROUP_W-1:0] sink_group;
    reg [COL_TILE_W-1:0] sink_col;
    reg [ROW_DRAIN_LANES*8-1:0] sink_data;
    assign rq_ready = !sink_valid || sink_ready;
    always @(posedge clk) begin
        if (rst) sink_valid <= 0;
        else if (rq_ready) begin
            sink_valid <= score_valid || rq_valid;
            if (score_valid || rq_valid) begin
                sink_data <= score_valid ? score_data : rq_int8_vec;
                sink_row <= score_valid ? score_addr[7:4] : rq_row;
                sink_group <= score_valid ? score_addr[1:0] : rq_group;
                sink_col <= score_valid ? score_addr[3:2] : rq_col_tile;
                sink_sm <= score_valid || rq_softmax_en;
                sink_last <= !score_valid && rq_last;
            end
        end
    end

    v3_int8_out_buf_softmax #(
        .P(P), .C(C), .LANES(ROW_DRAIN_LANES), .SM_LANES(SM_LANES), .COL_TILES(COL_TILES)
    ) u_int8_out_buf_softmax (
        .clk(clk), .rst(rst),
        .cfg_softmax_len(cfg_softmax_len),
        .softmax_start(softmax_start),
        .in_valid(sink_valid), .in_ready(sink_ready),
        .in_row(sink_row), .in_group(sink_group), .in_col_tile(sink_col),
        .in_softmax_en(sink_sm), .in_int8_vec(sink_data), .in_last(sink_last),
        .bypass_valid(bypass_valid),
        .bypass_ready(bypass_ready),
        .bypass_row(bypass_row),
        .bypass_group(bypass_group),
        .bypass_col_tile(bypass_col_tile),
        .bypass_int8_vec(bypass_int8_vec),
        .bypass_last(bypass_last),
        .sm_out_valid(sm_out_valid),
        .sm_out_ready(sm_out_ready),
        .sm_out_row(sm_out_row),
        .sm_out_col_tile(sm_out_col_tile),
        .sm_out_group(sm_out_group),
        .sm_out_sub(sm_out_sub),
        .sm_out_int8_vec(sm_out_int8_vec),
        .sm_out_mask(sm_out_mask),
        .sm_out_last(sm_out_last),
        .sm_done(sm_done)
    );
endmodule

`default_nettype wire
