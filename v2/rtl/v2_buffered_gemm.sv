// File / 文件: v2_buffered_gemm.sv | Author: wolf111108
// 共享 BRAM 按描述符复制到本地乒乓 bank；计算和装载可并行占用不同 bank。
// Shared operand BRAM feeds the double-buffered scalar or row-shift GEMM core.
// The default VC709 configuration has 2,868 KiB shared + 204 KiB tile storage.
`timescale 1ns/1ps
`default_nettype none

module v2_buffered_gemm #(
    parameter integer P = 8,
    parameter integer C = 256,
    parameter integer K_MAX = 768,
    parameter integer SHARED_WORDS = 183552,
    parameter integer ROW_DRAIN_LANES = 0, // 0/1: legacy scalar, >=2: weighted row drain.
    parameter integer READ_BYTES_PER_CYCLE = 0,
    localparam integer LANES = ROW_DRAIN_LANES > 1 ? ROW_DRAIN_LANES : 1,
    localparam integer WORD_AW = (SHARED_WORDS > 1) ? $clog2(SHARED_WORDS) : 1,
    localparam integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1,
    localparam integer ROW_W = (P > 1) ? $clog2(P) : 1,
    localparam integer COL_W = (C > 1) ? $clog2(C) : 1
) (
    input  wire                    clk,
    input  wire                    rst,
    input  wire                    wr_valid,
    output wire                    wr_ready,
    input  wire [WORD_AW-1:0]      wr_word_addr,
    input  wire [127:0]            wr_data,
    input  wire                    load_valid,
    output wire                    load_ready,
    input  wire                    load_act,
    input  wire                    load_weight,
    input  wire                    load_bank,
    input  wire [K_AW-1:0]         load_k_last,
    input  wire [WORD_AW-1:0]      load_act_base,
    input  wire [WORD_AW-1:0]      load_weight_base,
    output wire                    load_busy,
    output wire                    load_done,
    output wire                    load_error,
    input  wire                    cfg_we,
    input  wire [COL_W-1:0]        cfg_col,
    input  wire signed [6:0]       cfg_exp,
    input  wire                    compute,
    input  wire                    compute_bank,
    input  wire                    first_tile,
    input  wire [1:0]              digit_plane,
    input  wire [K_AW-1:0]         k_last,
    input  wire                    skip_enable,
    input  wire                    drain,
    output wire                    cmd_ready,
    output wire                    compute_done,
    output wire                    drain_done,
    output wire                    issue_valid,
    output wire                    out_valid,
    input  wire                    out_ready,
    output wire [ROW_W-1:0]        out_row,
    output wire [COL_W-1:0]        out_col,
    output wire signed [31:0]      out_acc,
    output wire [31:0]             out_fp32,
    output wire                    out_last,
    input  wire [1:0]              weight_code,  // ACC term shift = 2*weight_code in row mode.
    output wire [LANES*32-1:0]     out_acc_vec,
    output wire [LANES*32-1:0]     out_fp32_vec,
    output wire [LANES-1:0]        out_lane_mask
);
    wire core_ready, loader_ready;
    wire tile_bank, act_we, weight_we;
    wire [K_AW-1:0] tile_addr;
    wire [P*8-1:0] act_data;
    wire [C*4-1:0] weight_data;
    reg computing_q, compute_bank_q;

    // A drain uses only the accumulators. A compute owns one operand bank
    // through its final PE update, allowing the other bank to be filled.
    wire compute_blocked = load_busy && (tile_bank == compute_bank);
    assign cmd_ready = core_ready && (drain || !compute_blocked);
    wire start_compute = compute && !drain && cmd_ready;
    wire bank_in_use = computing_q && !compute_done && (compute_bank_q == load_bank);
    wire bank_claimed = start_compute && (compute_bank == load_bank);
    wire can_load = !bank_in_use && !bank_claimed;
    assign load_ready = loader_ready && can_load;

    always @(posedge clk) begin
        if (rst) begin
            computing_q <= 1'b0;
            compute_bank_q <= 1'b0;
        end else if (start_compute) begin
            computing_q <= 1'b1;
            compute_bank_q <= compute_bank;
        end else if (compute_done) begin
            computing_q <= 1'b0;
        end
    end

    v2_shared_tile_loader #(
        .P(P), .C(C), .K_MAX(K_MAX), .SHARED_WORDS(SHARED_WORDS),
        .READ_BYTES_PER_CYCLE(READ_BYTES_PER_CYCLE)
    ) u_shared_loader (
        .clk(clk), .rst(rst),
        .wr_valid(wr_valid), .wr_ready(wr_ready), .wr_word_addr(wr_word_addr), .wr_data(wr_data),
        .load_valid(load_valid && can_load), .load_ready(loader_ready),
        .load_act(load_act), .load_weight(load_weight), .load_bank(load_bank),
        .load_k_last(load_k_last), .load_act_base(load_act_base), .load_weight_base(load_weight_base),
        .load_busy(load_busy), .load_done(load_done), .load_error(load_error),
        .act_we(act_we), .weight_we(weight_we), .tile_bank(tile_bank),
        .tile_addr(tile_addr), .act_data(act_data), .weight_data(weight_data)
    );

    v2_gemm_core #(
        .P(P), .C(C), .K_MAX(K_MAX), .ROW_DRAIN_LANES(ROW_DRAIN_LANES)
    ) u_core (
        .clk(clk), .rst(rst),
        .act_we(act_we), .act_bank(tile_bank), .act_addr(tile_addr), .act_data(act_data),
        .weight_we(weight_we), .weight_bank(tile_bank), .weight_addr(tile_addr), .weight_data(weight_data),
        .cfg_we(cfg_we), .cfg_col(cfg_col), .cfg_exp(cfg_exp),
        .compute(start_compute), .compute_bank(compute_bank), .first_tile(first_tile),
        .digit_plane(digit_plane), .weight_code(weight_code), .k_last(k_last), .skip_enable(skip_enable),
        .drain(drain && cmd_ready), .cmd_ready(core_ready), .compute_done(compute_done),
        .drain_done(drain_done), .issue_valid(issue_valid), .out_valid(out_valid),
        .out_ready(out_ready), .out_row(out_row), .out_col(out_col), .out_acc(out_acc),
        .out_fp32(out_fp32), .out_last(out_last), .out_acc_vec(out_acc_vec),
        .out_fp32_vec(out_fp32_vec), .out_lane_mask(out_lane_mask)
    );
endmodule

`default_nettype wire
