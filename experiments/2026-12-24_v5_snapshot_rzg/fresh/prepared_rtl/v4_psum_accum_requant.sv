// =====================================================================
// File: v4/rtl/v4_psum_accum_requant.sv
// EN: Area-optimized 64-lane 24-bit partial-sum shift-accumulator + 7.5 KiB
//     Psum BRAM + 64-lane Power-of-Two (PoT) right-shift INT8
//     requantizer using a 4-stage trimmed 9-bit barrel selector and parallel
//     high-bit overflow detection (0 DSPs, ~35 LUT/lane requantizer).
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module v4_psum_accum_requant #(
    parameter integer P = 10,
    parameter integer C = 256,
    parameter integer LANES = 64,
    parameter integer PLANE_W = 12,
    parameter integer ACC_W = 24, // |ACC| <= 128*8*4096 = 2^22 < 2^23 (lossless for pi0.5)
    parameter integer ROW_W = (P > 1) ? $clog2(P) : 1,
    parameter integer GROUP_W = (C > LANES) ? $clog2((C + LANES - 1) / LANES) : 1,
    parameter integer COL_TILE_W = 2
) (
    input  wire                        clk,
    input  wire                        rst,

    input wire [2:0] cfg_m,
    // Drain metadata latched per drain command
    input  wire [1:0]                  cfg_plane,       // 0..3 -> shift left by 2*plane
    input  wire                        cfg_first_accum, // 1: overwrite Psum BRAM (BG0 of first K-tile)
    input  wire                        cfg_final_plane, // 1: emit PoT-requantized INT8 on this drain
    input  wire [4:0]                  cfg_pot_shift,   // Right-shift n for M = 2^-n
    input  wire [COL_TILE_W-1:0]       cfg_col_tile,    // Column tile index (0..3 for QK 1024 cols)
    input  wire                        cfg_softmax_en,  // 1: forward to Softmax buffer; 0: bypass

    // Stream input from v4_row_drain (64 x signed PLANE_W-bit)
    input  wire                        in_valid,
    output wire                        in_ready,
    input  wire [ROW_W-1:0]            in_row,
    input  wire [GROUP_W-1:0]          in_group,
    input  wire [LANES*PLANE_W-1:0]         in_plane_vec,
    input  wire                        in_last,

    // Stream output to v3_int8_out_buf_softmax (64 x signed 8-bit)
    output reg                         out_valid,
    input  wire                        out_ready,
    output reg  [ROW_W-1:0]            out_row,
    output reg  [GROUP_W-1:0]          out_group,
    output reg  [COL_TILE_W-1:0]       out_col_tile,
    output reg                         out_softmax_en,
    output reg  [LANES*8-1:0]          out_int8_vec,
    output reg                         out_last,
    output reg                         accum_done       // Pulse when non-final drain finishes
);
    localparam integer GROUPS = (C + LANES - 1) / LANES;
    localparam integer DEPTH = 5 * P * GROUPS; // independent partial sums across M
    localparam integer ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1;

    wire pipe_stall = out_valid && !out_ready;
    assign in_ready = !rst && !pipe_stall;

    wire accept = in_valid && in_ready;
    // First contribution overwrites the word. Keep the read port idle.
    wire psum_rd_en = accept && !cfg_first_accum;
    wire [ADDR_W-1:0] in_addr = ADDR_W'(cfg_m * (P * GROUPS) + in_group * P + in_row);

    // 37.5 KiB 24-bit Psum Buffer (200 x 1536-bit, SDP BRAM36-inferred)
    (* ram_style = "block" *) reg [LANES*ACC_W-1:0] psum_mem [0:DEPTH-1];
    reg [LANES*ACC_W-1:0] rd_psum_q;

    // Register only non-final contributions on the return path to RAM.
    // A plane visits each address once per 40 beats. Stalling freezes the
    // write request with its data, without reissuing the memory operation.
    reg wb_valid_q, wb_last_q;
    reg [ADDR_W-1:0] wb_addr_q;
    reg [LANES*ACC_W-1:0] wb_data_q;

    // Stage 1 registers (aligned with synchronous BRAM read rd_psum_q)
    reg                    s1_valid_q;
    reg [ADDR_W-1:0]       s1_addr_q;
    reg [ROW_W-1:0]        s1_row_q;
    reg [GROUP_W-1:0]      s1_group_q;
    reg [LANES*PLANE_W-1:0]     s1_plane_vec_q;
    reg                    s1_last_q;
    reg [1:0]              s1_plane_q;
    reg                    s1_first_q;
    reg                    s1_final_q;
    reg [4:0]              s1_shift_q;
    reg [15:0]             s1_ovf_mask_q; // Shared 16-bit overflow mask = 16'hFFFF << sh
    reg [COL_TILE_W-1:0]   s1_col_tile_q;
    reg                    s1_softmax_q;

    // Stage 2 registers (pipelined boundary between ACC24 add and PoT requant for 200 MHz!)
    reg                    s2_valid_q;
    reg [ROW_W-1:0]        s2_row_q;
    reg [GROUP_W-1:0]      s2_group_q;
    reg [COL_TILE_W-1:0]   s2_col_tile_q;
    reg                    s2_softmax_q;
    reg                    s2_last_q;
    reg [4:0]              s2_shift_q;
    reg [15:0]             s2_ovf_mask_q;
    reg [LANES*ACC_W-1:0]  s2_acc_vec_q;

    wire [LANES*ACC_W-1:0] acc_next_vec;
    wire [LANES*8-1:0]     requant_vec;

    // Bit-exact trimmed 9-bit barrel selector + 9-bit round-half-up + parallel overflow check
    // Supports full 5-bit shift range sh in [0..31] without silent wraparound.
    function automatic signed [7:0] pot_requant_lane24(
        input signed [23:0] acc_val,
        input [4:0]         sh,
        input [15:0]        ovf_mask
    );
        reg [24:0] x;
        reg [15:0] s1;
        reg [11:0] s2;
        reg [9:0]  s3;
        reg [8:0]  s4;
        reg [17:0] x_hi;
        reg signed [7:0] win;
        reg              rbit;
        reg signed [8:0] q9;
        reg [15:0]       diff;
        reg              ovf;
        begin
            if (sh >= 5'd24) begin
                pot_requant_lane24 = 8'sd0;
            end else begin
                if (sh[4]) begin
                    // sh in [16..23]: cannot overflow INT8; select 9-bit window from sign-extended top bits
                    x_hi = {{9{acc_val[23]}}, acc_val[23:15]};
                    s4   = x_hi[sh[2:0] +: 9];
                    ovf  = 1'b0;
                end else begin
                    // sh in [0..15]: 4-stage trimmed 9-bit barrel selector (16 -> 12 -> 10 -> 9)
                    x  = {acc_val, 1'b0};
                    s1 = sh[3] ? x[23:8]  : x[15:0];
                    s2 = sh[2] ? s1[15:4] : s1[11:0];
                    s3 = sh[1] ? s2[11:2] : s2[9:0];
                    s4 = sh[0] ? s3[9:1]  : s3[8:0];
                    diff = acc_val[22:7] ^ {16{acc_val[23]}};
                    ovf  = |(diff & ovf_mask);
                end
                win  = s4[8:1];
                rbit = s4[0];
                q9   = {win[7], win} + {8'b0, rbit};

                if (ovf)
                    pot_requant_lane24 = acc_val[23] ? -8'sd128 : 8'sd127;
                else if (!q9[8] && q9[7]) // +127 + 1 = +128
                    pot_requant_lane24 = 8'sd127;
                else
                    pot_requant_lane24 = q9[7:0];
            end
        end
    endfunction

    genvar lane;
    generate
        for (lane = 0; lane < LANES; lane = lane + 1) begin : g_lane
            // Stage 1: 24-bit plane shift + accumulate
            wire signed [PLANE_W-1:0] plane_sum = s1_plane_vec_q[lane*PLANE_W +: PLANE_W];
            wire signed [23:0] p24_ext = {{(24-PLANE_W){plane_sum[PLANE_W-1]}}, plane_sum};
            wire signed [23:0] p24_shifted =
                (s1_plane_q == 2'd0) ?  p24_ext :
                (s1_plane_q == 2'd1) ? (p24_ext <<< 2) :
                (s1_plane_q == 2'd2) ? (p24_ext <<< 4) :
                                       (p24_ext <<< 6);
            wire signed [23:0] old_acc = rd_psum_q[lane*ACC_W +: ACC_W];
            assign acc_next_vec[lane*ACC_W +: ACC_W] = s1_first_q ? p24_shifted : (old_acc + p24_shifted);

            // Stage 2: Trimmed 9-bit PoT right-shift requantizer -> signed INT8
            wire signed [23:0] s2_acc = s2_acc_vec_q[lane*ACC_W +: ACC_W];
            assign requant_vec[lane*8 +: 8] = pot_requant_lane24(s2_acc, s2_shift_q, s2_ovf_mask_q);
        end
    endgenerate

    always @(posedge clk) begin
        if (rst) begin
            wb_valid_q <= 1'b0;
            s1_valid_q <= 1'b0;
            s2_valid_q <= 1'b0;
            out_valid <= 1'b0;
            accum_done <= 1'b0;
        end else begin
            accum_done <= 1'b0;
            if (!pipe_stall) begin
                // Stage 0 -> Stage 1 (sync BRAM read)
                s1_valid_q <= accept;
                if (psum_rd_en)
                    rd_psum_q <= psum_mem[in_addr];
                if (accept) begin
                    s1_addr_q     <= in_addr;
                    s1_row_q      <= in_row;
                    s1_group_q    <= in_group;
                    s1_plane_vec_q <= in_plane_vec;
                    s1_last_q     <= in_last;
                    s1_plane_q    <= cfg_plane;
                    s1_first_q    <= cfg_first_accum;
                    s1_final_q    <= cfg_final_plane;
                    s1_shift_q    <= cfg_pot_shift;
                    s1_ovf_mask_q <= cfg_pot_shift[4] ? 16'h0000 : (16'hFFFF << cfg_pot_shift[3:0]);
                    s1_col_tile_q <= cfg_col_tile;
                    s1_softmax_q  <= cfg_softmax_en;
                end

                if (wb_valid_q) begin
                    psum_mem[wb_addr_q] <= wb_data_q;
                    accum_done <= wb_last_q;
                end
                wb_valid_q <= s1_valid_q && !s1_final_q;
                // Final contributions still bypass RAM and go to requant.
                s2_valid_q <= 1'b0;
                if (s1_valid_q) begin
                    if (!s1_final_q) begin
                        wb_addr_q <= s1_addr_q;
                        wb_data_q <= acc_next_vec;
                        wb_last_q <= s1_last_q;
                    end else begin
                        s2_valid_q    <= 1'b1;
                        s2_row_q      <= s1_row_q;
                        s2_group_q    <= s1_group_q;
                        s2_col_tile_q <= s1_col_tile_q;
                        s2_softmax_q  <= s1_softmax_q;
                        s2_last_q     <= s1_last_q;
                        s2_shift_q    <= s1_shift_q;
                        s2_ovf_mask_q <= s1_ovf_mask_q;
                        s2_acc_vec_q  <= acc_next_vec;
                    end
                end

                // Stage 2 -> INT8 output register
                out_valid <= s2_valid_q;
                if (s2_valid_q) begin
                    out_row        <= s2_row_q;
                    out_group      <= s2_group_q;
                    out_col_tile   <= s2_col_tile_q;
                    out_softmax_en <= s2_softmax_q;
                    out_int8_vec   <= requant_vec;
                    out_last       <= s2_last_q;
                end
            end
        end
    end
endmodule

`default_nettype wire
