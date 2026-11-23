// File: tb_v2_gemm.sv
// Author: wolf111108
// EN: Load alternating banks, accumulate K tiles, check row-major output and count clock edges.
// 中文：交替装载双缓冲，跨 K 块累加，校验行优先结果并记录各阶段的时钟边沿。
`timescale 1ns/1ps
`default_nettype none
module tb_v2_gemm;
    localparam P = `TB_P, C = `TB_C, K = `TB_K, TILES = `TB_TILES;
    localparam KW = K > 1 ? $clog2(K) : 1;
    localparam RW = P > 1 ? $clog2(P) : 1;
    localparam CW = C > 1 ? $clog2(C) : 1;
    localparam OUTPUT_WIDTH = RW+CW+65;

    reg clk = 0;
    always #2.5 clk = ~clk;
    reg rst = 1;
    reg act_we = 0, weight_we = 0, cfg_we = 0;
    reg act_bank = 0, weight_bank = 0;
    reg [KW-1:0] act_addr = 0, weight_addr = 0;
    reg [P*8-1:0] act_data = 0;
    reg [C*4-1:0] weight_data = 0;
    reg [CW-1:0] cfg_col = 0;
    reg signed [6:0] cfg_exp = 0;
    reg compute = 0, compute_bank = 0, first_tile = 0, skip_enable = 0;
    reg [KW-1:0] k_last = 0;
    reg [1:0] digit_plane = 0;
    reg drain = 0, out_ready = 1;
    wire cmd_ready, compute_done, drain_done, issue_valid, out_valid, out_last;
    wire [RW-1:0] out_row;
    wire [CW-1:0] out_col;
    wire signed [31:0] out_acc;
    wire [31:0] out_fp32;
    v2_gemm_core #(.P(P), .C(C), .K_MAX(K)) dut (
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
        .cfg_we(cfg_we),
        .cfg_col(cfg_col),
        .cfg_exp(cfg_exp),
        .compute(compute),
        .compute_bank(compute_bank),
        .first_tile(first_tile),
        .k_last(k_last),
        .digit_plane(digit_plane),
        .skip_enable(skip_enable),
        .drain(drain),
        .cmd_ready(cmd_ready),
        .compute_done(compute_done),
        .drain_done(drain_done),
        .issue_valid(issue_valid),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_row(out_row),
        .out_col(out_col),
        .out_acc(out_acc),
        .out_fp32(out_fp32),
        .out_last(out_last)
    );

    reg [8*P-1:0] act_vectors[0:TILES*K-1];
    reg [4*C-1:0] weight_vectors[0:TILES*K-1];
    reg signed [6:0] scales[0:C-1];
    reg [31:0] expected_acc[0:P*C-1], expected_fp[0:P*C-1];

    integer cycle = 0, output_count = 0, stall_count = 0;
    integer accepted = 0, completed = 0, drain_starts = 0, drain_ends = 0;
    integer drain_start_edge, drain_done_edge, last_out_edge;
    integer load_start_edge[0:TILES-1], load_end_edge[0:TILES-1];
    integer compute_start_edge[0:TILES-1], compute_done_edge[0:TILES-1];
    integer issued[0:TILES-1], load_beats[0:TILES-1];
    integer loading = 0, last_k, use_skip, stall;
    integer selected_plane, capture_fd = 0;
    reg stalled_q = 0, held_last_once = 0;
    reg [OUTPUT_WIDTH-1:0] held_payload;
    wire [OUTPUT_WIDTH-1:0] payload = {out_row, out_col, out_last, out_acc, out_fp32};

    // All timestamps are sampled before sequential updates at the rising edge.
    always @(posedge clk) begin
        cycle = cycle + 1;
        if (!rst) begin
            if (act_we && weight_we) begin
                if (load_beats[loading] == 0)
                    load_start_edge[loading] = cycle;
                load_end_edge[loading] = cycle;
                load_beats[loading] = load_beats[loading] + 1;
            end
            if (compute_done) begin
                if (completed >= accepted)
                    $fatal(1, "unexpected compute_done at cycle %0d", cycle);
                compute_done_edge[completed] = cycle;
                completed = completed + 1;
            end
            if (compute && cmd_ready) begin
                if (accepted >= TILES || accepted != completed)
                    $fatal(1, "unexpected command overlap at cycle %0d", cycle);
                compute_start_edge[accepted] = cycle;
                accepted = accepted + 1;
            end
            if (issue_valid) begin
                if (accepted != completed + 1)
                    $fatal(1, "issue outside compute at cycle %0d", cycle);
                issued[completed] = issued[completed] + 1;
            end
            if (drain && cmd_ready) begin
                drain_starts = drain_starts + 1;
                drain_start_edge = cycle;
            end
            if (stalled_q && (out_valid !== 1'b1 || payload !== held_payload))
                $fatal(1, "output changed while stalled at cycle %0d", cycle);
            stalled_q = out_valid && !out_ready;
            if (stalled_q) begin
                stall_count = stall_count + 1;
                held_payload = payload;
                if (out_last)
                    held_last_once = 1;
            end
            if (out_valid && out_ready) begin
                if (drain_starts != 1 || output_count >= P*C ||
                    out_row !== RW'(output_count/C) || out_col !== CW'(output_count%C) ||
                    out_acc !== expected_acc[output_count] || out_fp32 !== expected_fp[output_count] ||
                    out_last !== (output_count == P*C-1))
                    $fatal(1, "beat %0d: row/col=%0d/%0d ACC=%h/%h FP=%h/%h last=%b",
                           output_count, out_row, out_col, out_acc, expected_acc[output_count],
                           out_fp32, expected_fp[output_count], out_last);
                if (capture_fd != 0)
                    $fdisplay(capture_fd, "%08h %08h", out_acc, out_fp32);
                last_out_edge = cycle;
                output_count = output_count + 1;
            end
            if (drain_done) begin
                if (output_count != P*C || drain_ends != 0)
                    $fatal(1, "early or duplicate drain_done at cycle %0d", cycle);
                drain_ends = drain_ends + 1;
                drain_done_edge = cycle;
            end
        end
    end

    always @(negedge clk) begin
        if (rst || stall == 0)
            out_ready = 1;
        else
            out_ready = (cycle % 13 > 5) && !(out_valid && out_last && !held_last_once);
    end

    function automatic integer rows(input integer tile);
        rows = (tile == TILES-1) ? last_k : K;
    endfunction

    task automatic load_tile(input integer tile);
        integer j;
        begin
            loading = tile;
            act_bank = tile[0];
            weight_bank = tile[0];
            act_we = 1;
            weight_we = 1;
            for (j = 0; j < rows(tile); j = j + 1) begin
                act_addr = KW'(j);
                weight_addr = KW'(j);
                act_data = act_vectors[tile*K+j];
                weight_data = weight_vectors[tile*K+j];
                @(negedge clk);
            end
            act_we = 0;
            weight_we = 0;
        end
    endtask

    integer t, j;
    initial begin
        if (!$value$plusargs("last_k=%d", last_k) || !$value$plusargs("skip=%d", use_skip) ||
            !$value$plusargs("plane=%d", selected_plane) ||
            !$value$plusargs("stall=%d", stall)) $fatal(1, "missing runner arguments");
        if ($test$plusargs("capture_outputs")) begin
            capture_fd = $fopen($sformatf("rtl_outputs_plane%0d.mem", selected_plane), "w");
            if (capture_fd == 0) $fatal(1, "cannot open capture file");
        end
        $readmemh("act.mem", act_vectors);
        $readmemh("weight.mem", weight_vectors);
        $readmemh("exp.mem", scales);
        $readmemh("acc.mem", expected_acc);
        $readmemh("fp32.mem", expected_fp);
        for (t = 0; t < TILES; t = t+1) begin
            load_beats[t] = 0;
            issued[t] = 0;
        end
        repeat (3) @(negedge clk);
        rst = 0;
        for (j = 0; j < C; j = j+1) begin
            cfg_we = 1;
            cfg_col = CW'(j);
            // The first column is corrected at the drain boundary below.
            cfg_exp = (j == 0) ? (scales[j] ^ 7'd1) : scales[j];
            @(negedge clk);
        end
        cfg_we = 0;
        load_tile(0);
        for (t = 0; t < TILES; t = t+1) begin
            while (!cmd_ready) @(negedge clk);
            compute_bank = t[0];
            first_tile = (t == 0);
            digit_plane = 2'(selected_plane);
            k_last = KW'(rows(t)-1);
            skip_enable = (use_skip != 0);
            compute = 1;
            @(negedge clk);
            compute = 0;
            digit_plane = ~digit_plane; // The DUT must latch its command on acceptance.
            if (t < TILES-1)
                load_tile(t+1);
        end
        cfg_col = '0;
        cfg_exp = scales[0];
        cfg_we = !skip_enable;
        while (!cmd_ready) @(negedge clk);
        // Dense: final write was one edge before drain. Sparse: write and
        // drain on the same edge. In both cases the first output uses it.
        cfg_we = skip_enable;
        drain = 1;
        @(negedge clk);
        drain = 0;
        cfg_we = 0;
        cfg_exp = ~cfg_exp;
        while (drain_ends == 0) @(negedge clk);
        repeat (4) @(negedge clk);
        if (accepted != TILES || completed != TILES || drain_starts != 1 ||
            !cmd_ready || (stall != 0 && !held_last_once)) $fatal(1, "missing completion or coverage");
        for (t = 0; t < TILES; t = t+1) begin
            if (load_beats[t] != rows(t)) $fatal(1, "missing loads for tile %0d", t);
            $display("TILE %0d %0d %0d %0d %0d %0d", t, load_start_edge[t], load_end_edge[t],
                     compute_start_edge[t], compute_done_edge[t], issued[t]);
        end
        $display("DRAIN %0d %0d %0d %0d %0d", drain_start_edge, drain_done_edge, last_out_edge,
                 output_count, stall_count);
        if (capture_fd != 0) $fclose(capture_fd);
        $display("GEMM_PASS");
        $finish;
    end

    initial begin
        repeat (300 + TILES*(16*K+64) + 16*P*C + C) @(posedge clk);
        $fatal(1, "timeout: accepted=%0d completed=%0d outputs=%0d", accepted, completed, output_count);
    end
endmodule
`default_nettype wire
