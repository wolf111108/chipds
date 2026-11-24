// File / 文件: v2_buffered_registered.sv | Author: wolf111108
// VC709 片内收发寄存器与缓冲核共用板载时钟，用于实现阶段的接口时序检查。
// VC709 physical timing fixture. Each core port bit sees an on-chip source
// or sink FF. Feedback keeps every bit live, with one observation LED.
`timescale 1ns/1ps
`default_nettype none

module v2_buffered_registered #(
    parameter integer P = 8,
    parameter integer C = 256,
    parameter integer K_MAX = 768,
    parameter integer SHARED_WORDS = 183552,
    parameter integer ROW_DRAIN_LANES = 0,
    localparam integer LANES = ROW_DRAIN_LANES > 1 ? ROW_DRAIN_LANES : 1,
    localparam integer DIGIT_CMD_W = ROW_DRAIN_LANES > 1 ? 4 : 2,
    localparam integer FLAGS_W = ROW_DRAIN_LANES > 1 ? LANES+1 : 1,
    localparam integer WORD_AW = (SHARED_WORDS > 1) ? $clog2(SHARED_WORDS) : 1,
    localparam integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1,
    localparam integer ROW_W = (P > 1) ? $clog2(P) : 1,
    localparam integer COL_W = (C > 1) ? $clog2(C) : 1
) (
    input wire sys_clk_p,
    input wire sys_clk_n,
    output wire led_observe
);
    wire clk_in, clk;
    IBUFDS u_sysclk (.I(sys_clk_p), .IB(sys_clk_n), .O(clk_in));
    BUFG u_bufg (.I(clk_in), .O(clk));

    typedef struct packed {
        logic rst, wr_valid;
        logic [WORD_AW-1:0] wr_word_addr;
        logic [127:0] wr_data;
        logic load_valid, load_act, load_weight, load_bank;
        logic [K_AW-1:0] load_k_last;
        logic [WORD_AW-1:0] load_act_base, load_weight_base;
        logic cfg_we;
        logic [COL_W-1:0] cfg_col;
        logic signed [6:0] cfg_exp;
        logic compute, compute_bank, first_tile;
        logic [DIGIT_CMD_W-1:0] digit_cmd; // plane in [1:0], optional weight_code in [3:2].
        logic [K_AW-1:0] k_last;
        logic skip_enable, drain, out_ready;
    } launch_t;
    typedef struct packed {
        logic wr_ready, load_ready, load_busy, load_done, load_error;
        logic cmd_ready, compute_done, drain_done, issue_valid, out_valid;
        logic [ROW_W-1:0] out_row;
        logic [COL_W-1:0] out_col;
        logic [LANES*32-1:0] out_acc;
        logic [LANES*32-1:0] out_fp32;
        logic [FLAGS_W-1:0] out_flags; // last in bit 0, optional lane mask above it.
    } capture_t;

    (* DONT_TOUCH = "yes", SHREG_EXTRACT = "no" *) launch_t launch_q = '0;
    (* DONT_TOUCH = "yes" *) capture_t capture_q = '0;
    wire launch_t cmd = launch_q;
    wire capture_t result;

    wire [1:0] weight_code;
    wire [LANES-1:0] lane_mask;
    wire last;
    generate
        if (ROW_DRAIN_LANES > 1) begin : g_vector_ports
            assign weight_code = cmd.digit_cmd[3:2];
            assign result.out_flags = {lane_mask, last};
        end else begin : g_scalar_ports
            assign weight_code = 2'b0;
            assign result.out_flags = last;
        end
    endgenerate

    // Fold all captured chunks into the launch ring, including vector bits
    // above its width. The DUT sees a registered sink and independent ready.
    localparam integer LAUNCH_BITS = $bits(launch_t);
    function automatic [LAUNCH_BITS-1:0] fold_capture(input capture_t captured);
        integer offset;
        begin
            fold_capture = '0;
            for (offset = 0; offset < $bits(capture_t); offset = offset + LAUNCH_BITS)
                fold_capture = fold_capture ^ LAUNCH_BITS'(captured >> offset);
        end
    endfunction
    always @(posedge clk) begin
        launch_q <= (launch_q << 1) ^ LAUNCH_BITS'(!cmd.rst) ^ fold_capture(capture_q);
        capture_q <= result;
    end
    assign led_observe = capture_q.out_flags[0];

    (* KEEP_HIERARCHY = "yes" *)
    v2_buffered_gemm #(
        .P(P), .C(C), .K_MAX(K_MAX), .SHARED_WORDS(SHARED_WORDS),
        .ROW_DRAIN_LANES(ROW_DRAIN_LANES)
    ) u_dut (
        .clk(clk), .rst(cmd.rst),
        .wr_valid(cmd.wr_valid), .wr_ready(result.wr_ready),
        .wr_word_addr(cmd.wr_word_addr), .wr_data(cmd.wr_data),
        .load_valid(cmd.load_valid), .load_ready(result.load_ready),
        .load_act(cmd.load_act), .load_weight(cmd.load_weight), .load_bank(cmd.load_bank),
        .load_k_last(cmd.load_k_last), .load_act_base(cmd.load_act_base),
        .load_weight_base(cmd.load_weight_base), .load_busy(result.load_busy),
        .load_done(result.load_done), .load_error(result.load_error),
        .cfg_we(cmd.cfg_we), .cfg_col(cmd.cfg_col), .cfg_exp(cmd.cfg_exp),
        .compute(cmd.compute), .compute_bank(cmd.compute_bank), .first_tile(cmd.first_tile),
        .digit_plane(cmd.digit_cmd[1:0]), .weight_code(weight_code), .k_last(cmd.k_last), .skip_enable(cmd.skip_enable),
        .drain(cmd.drain), .cmd_ready(result.cmd_ready), .compute_done(result.compute_done),
        .drain_done(result.drain_done), .issue_valid(result.issue_valid),
        .out_valid(result.out_valid), .out_ready(cmd.out_ready),
        .out_row(result.out_row), .out_col(result.out_col),
        .out_acc(), .out_fp32(), .out_last(last), // Lane zero is included in both vectors.
        .out_acc_vec(result.out_acc), .out_fp32_vec(result.out_fp32), .out_lane_mask(lane_mask)
    );
endmodule

`default_nettype wire
