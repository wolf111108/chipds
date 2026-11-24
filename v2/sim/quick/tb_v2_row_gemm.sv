// Each K tile is loaded once, then processed by four resident compute commands.
// Compare every accepted lane to an independent, row-major A8 x W4 reference.
`timescale 1ns/1ps
`default_nettype none
`ifndef TB_LANES
`define TB_LANES 32
`endif
module tb_v2_row_gemm;
    localparam P = `TB_P, C = `TB_C, K = `TB_K, TILES = `TB_TILES, L = `TB_LANES;
    localparam KW = K > 1 ? $clog2(K) : 1;
    localparam RW = P > 1 ? $clog2(P) : 1;
    localparam CW = C > 1 ? $clog2(C) : 1;
    localparam GROUPS = (C+L-1)/L, BEATS = P*GROUPS;
    localparam PAYLOAD_W = RW + CW + 65*L + 1;

    reg clk = 0, rst = 1;
    always #2.5 clk = ~clk;
    reg act_we = 0, act_bank = 0, weight_we = 0, weight_bank = 0;
    reg [KW-1:0] act_addr = 0, weight_addr = 0;
    reg [P*8-1:0] act_data = 0;
    reg [C*4-1:0] weight_data = 0;
    reg cfg_we = 0;
    reg [CW-1:0] cfg_col = 0;
    reg signed [6:0] cfg_exp = 0;
    reg compute = 0, compute_bank = 0, first_tile = 0, skip_enable = 0;
    reg [KW-1:0] k_last = 0;
    reg [1:0] digit_plane = 0, weight_code = 0;
    reg drain = 0, out_ready = 1;
    wire cmd_ready, compute_done, drain_done, issue_valid, out_valid, out_last;
    wire [RW-1:0] out_row;
    wire [CW-1:0] out_col;
    wire [L-1:0] out_keep;
    wire [32*L-1:0] out_acc, out_fp32;
    v2_gemm_core #(.P(P), .C(C), .K_MAX(K), .ROW_DRAIN_LANES(L)) dut (
        .out_acc_vec(out_acc), .out_fp32_vec(out_fp32), .out_lane_mask(out_keep),
        .out_acc(), .out_fp32(), .*
    );

    reg [8*P-1:0] activations [0:TILES*K-1];
    reg [4*C-1:0] weights [0:TILES*K-1];
    reg signed [6:0] scales [0:C-1];
    reg [31:0] expected_acc [0:P*C-1], expected_fp [0:P*C-1];

    integer cycle = 0, accepted = 0, completed = 0, beat = 0, shifts = 0;
    integer stalls = 0, beat_stalls = 0, directed_holds = 0;
    integer first_in = 0, last_in = 0, input_stalls = 0, scale_loads = 0;
    integer start_drain = 0, done_drain = 0, last_out = 0;
    integer load_start [0:TILES-1], load_end [0:TILES-1], load_beats [0:TILES-1];
    integer compute_start [0:4*TILES-1], compute_end [0:4*TILES-1], issued [0:4*TILES-1];
    integer loading = 0, last_k, skip, stall, capture_fd = 0;
    reg check_pe_state;
    reg stalled_q = 0, probe = 0;
    reg [15:0] lfsr = 16'h42dc;
    reg [PAYLOAD_W-1:0] held;
    wire [PAYLOAD_W-1:0] payload = {out_row, out_col, out_last, out_keep, out_acc, out_fp32};
    wire directed_stall = (out_row == RW'(P/2)) || (out_row == 0);
    wire pe_valid = dut.g_row_drain.u_row_drain.pe_valid;
    wire pe_ready = dut.g_row_drain.u_row_drain.dequant_ready;
    wire [RW-1:0] issue_row = dut.g_row_drain.u_row_drain.issue_row_q;
    wire load_scale = dut.g_row_drain.u_row_drain.load_scale;
    localparam GW = GROUPS > 1 ? $clog2(GROUPS) : 1;
    wire [GW+RW+32*L-1:0] pe_payload = {dut.drain_group, issue_row, dut.drain_sums};
    reg [GW+RW+32*L-1:0] held_pe;
    reg pe_stalled_q = 0;
    integer r, slot, lane, channel, idx;
    reg [P*C-1:0] observed = '0;

    // Compare every physical ACC against the state after all preceding shifts.
    // This catches an unselected column moving, including inside a 3-wide PE pack.
    task automatic check_array(input integer shift_count);
        integer c, row, shifted, group_id;
        reg [31:0] expected;
        begin
            for (c = 0; c < C; c = c+1) begin
                group_id = c%GROUPS;
                if (group_id < shift_count/P) shifted = P;
                else if (group_id == shift_count/P) shifted = shift_count%P;
                else shifted = 0;
                for (row = 0; row < P; row = row+1) begin
                    expected = (row >= shifted) ? expected_acc[(row-shifted)*C+c] : 32'b0;
                    if (dut.u_v2_pe_array.lane_sum[row][c] !== expected)
                        $fatal(1, "PE state mismatch [%0d,%0d] after %0d shifts", row, c, shift_count);
                end
            end
        end
    endtask

    always @(posedge clk) begin
        cycle = cycle + 1;
        if (!rst && !probe) begin
            if (act_we && weight_we) begin
                if (load_beats[loading] == 0)
                    load_start[loading] = cycle;
                load_end[loading] = cycle;
                load_beats[loading] = load_beats[loading] + 1;
            end
            if (compute_done) begin
                if (completed >= accepted) $fatal(1, "unexpected compute_done");
                compute_end[completed] = cycle;
                completed = completed + 1;
            end
            if (compute && cmd_ready) begin
                if (accepted >= 4*TILES || accepted != completed) $fatal(1, "overlapping compute");
                compute_start[accepted] = cycle;
                accepted = accepted + 1;
            end
            if (issue_valid) begin
                if (accepted != completed + 1) $fatal(1, "issue outside compute");
                issued[completed] = issued[completed] + 1;
            end
            if (drain && cmd_ready) begin
                if (start_drain != 0 || completed != 4*TILES) $fatal(1, "unexpected drain command");
                start_drain = cycle;
            end
            if (check_pe_state && start_drain != 0 && done_drain == 0)
                check_array(shifts);
            if (dut.row_shift !== (pe_valid && pe_ready))
                $fatal(1, "shift without PE/dequant handshake at cycle %0d", cycle);
            if (load_scale !== (dut.row_shift && (shifts%P == 0)))
                $fatal(1, "scale must load once on the first token of each channel group");
            if (pe_stalled_q && (pe_valid !== 1'b1 || pe_payload !== held_pe))
                $fatal(1, "PE group, row or sums changed under backpressure");
            pe_stalled_q = pe_valid && !pe_ready;
            if (pe_stalled_q) begin
                held_pe = pe_payload;
                input_stalls = input_stalls + 1;
            end
            if (dut.row_shift) begin
                r = P - 1 - shifts%P;
                slot = shifts/P;
                if (!stall && cycle != ((shifts == 0) ? start_drain+1 : last_in+1))
                    $fatal(1, "PE input bubble at vector %0d with continuously ready output", shifts);
                if (start_drain == 0 || shifts >= BEATS || dut.drain_group !== GW'(shifts/P) ||
                    issue_row !== RW'(r))
                    $fatal(1, "unexpected PE input at beat %0d", shifts);
                for (lane = 0; lane < L; lane = lane+1) begin
                    channel = lane*GROUPS + slot;
                    if (channel < C && dut.drain_sums[lane*32+:32] !== expected_acc[r*C+channel])
                        $fatal(1, "wrong bottom-row input [%0d,%0d] at beat %0d", r, channel, shifts);
                end
                if (shifts == 0) first_in = cycle;
                last_in = cycle;
                shifts = shifts + 1;
                if (load_scale) scale_loads = scale_loads + 1;
            end
            if (stalled_q && (out_valid !== 1'b1 || payload !== held))
                $fatal(1, "output changed under backpressure at cycle %0d", cycle);
            stalled_q = out_valid && !out_ready;
            if (stalled_q) begin
                held = payload;
                stalls = stalls + 1;
                beat_stalls = beat_stalls + 1;
            end
            if (out_valid && out_ready) begin
                r = P - 1 - beat%P;
                slot = beat/P;
                if (!stall && beat != 0 && cycle != last_out+1)
                    $fatal(1, "output bubble after vector %0d while continuously ready", beat);
                if (start_drain == 0 || beat >= BEATS || out_col !== CW'(slot) ||
                    out_row !== RW'(r) || out_last !== (beat == BEATS-1))
                    $fatal(1, "unexpected beat %0d: row=%0d slot=%0d last=%b", beat, out_row, out_col, out_last);
                for (lane = 0; lane < L; lane = lane+1) begin
                    channel = lane*GROUPS + slot;
                    if (out_keep[lane] !== (channel < C))
                        $fatal(1, "wrong lane mask at beat %0d lane %0d", beat, lane);
                    if (channel < C) begin
                        idx = r*C + channel;
                        if (observed[idx]) $fatal(1, "duplicate output [%0d,%0d]", r, channel);
                        observed[idx] = 1;
                        if ((^expected_acc[idx] === 1'bx) || (^expected_fp[idx] === 1'bx) ||
                            out_acc[32*lane+:32] !== expected_acc[idx] ||
                            out_fp32[32*lane+:32] !== expected_fp[idx])
                            $fatal(1, "[%0d,%0d] ACC=%h expected=%h FP=%h expected=%h",
                                   r, channel, out_acc[32*lane+:32], expected_acc[idx],
                                   out_fp32[32*lane+:32], expected_fp[idx]);
                        if (capture_fd != 0)
                            $fdisplay(capture_fd, "%0d %0d %08h %08h", out_row, channel,
                                      out_acc[32*lane+:32], out_fp32[32*lane+:32]);
                    end else if ({out_acc[32*lane+:32], out_fp32[32*lane+:32]} !== 64'b0)
                        $fatal(1, "nonzero padding at beat %0d lane %0d", beat, lane);
                end
                if (directed_stall && beat_stalls >= 3) directed_holds = directed_holds + 1;
                beat_stalls = 0;
                beat = beat + 1;
                last_out = cycle;
            end
            if (drain_done) begin
                if (done_drain != 0 || beat != BEATS || shifts != BEATS || !(&observed) ||
                    scale_loads != GROUPS || last_out != cycle-1)
                    $fatal(1, "drain_done mismatch: beats=%0d shifts=%0d", beat, shifts);
                done_drain = cycle;
            end
        end
    end

    always @(negedge clk) begin
        lfsr = {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
        if (probe) out_ready = 0;
        else if (!stall || rst) out_ready = 1;
        else out_ready = (|lfsr[1:0]) && !(out_valid && directed_stall && beat_stalls < 3);
    end

    function automatic integer rows(input integer t);
        rows = (t == TILES-1) ? last_k : K;
    endfunction

    task automatic load_tile(input integer t);
        integer i;
        begin
            loading = t;
            act_bank = t[0];
            weight_bank = t[0];
            act_we = 1;
            weight_we = 1;
            for (i = 0; i < rows(t); i = i+1) begin
                act_addr = KW'(i);
                weight_addr = KW'(i);
                act_data = activations[t*K+i];
                weight_data = weights[t*K+i];
                @(negedge clk);
            end
            act_we = 0;
            weight_we = 0;
        end
    endtask

    task automatic issue_command(input integer t, input integer g);
        begin
            while (!cmd_ready) @(negedge clk);
            compute_bank = t[0];
            first_tile = (t == 0 && g == 0);
            digit_plane = 2'(g);
            weight_code = $test$plusargs("remap_weights") ? 2'(3-g) : 2'(g);
            k_last = KW'(rows(t)-1);
            skip_enable = (skip != 0);
            compute = 1;
            @(negedge clk);
            compute = 0;
            // Change command fields immediately to expose live-pin dependencies.
            digit_plane = ~digit_plane;
            weight_code = ~weight_code;
        end
    endtask

    task automatic start_drain_command;
        begin
            while (!cmd_ready) @(negedge clk);
            drain = 1;
            @(negedge clk);
            drain = 0;
        end
    endtask

    task automatic reset_drain;
        begin
            rst = 1;
            @(negedge clk);
            rst = 0;
            // Wait long enough for any uncancelled read or conversion to emerge.
            repeat (10) begin
                if (out_valid !== 0 || drain_done !== 0 || compute_done !== 0 || dut.row_shift !== 0)
                    $fatal(1, "stale row shift, output or completion after reset");
                @(negedge clk);
            end
        end
    endtask

    // Alternate the collision between the highest active lane and lane zero.
    function automatic integer probe_channel(input integer s);
        probe_channel = (s%2 == 0) ? ((C-1-s)/GROUPS)*GROUPS + s : s;
    endfunction

    task automatic collide_scale_writes;
        integer s, col;
        begin
            for (s = 0; s < GROUPS; s = s+1) begin
                col = probe_channel(s);
                // Only the first accepted token samples the scale. Set its
                // golden value on that exact edge, then overwrite the table.
                while (!(dut.row_shift && shifts == P*s)) @(negedge clk);
                cfg_we = 1;
                cfg_col = CW'(col);
                cfg_exp = scales[col];
                @(negedge clk);
                cfg_exp = ~scales[col];
                @(negedge clk);
                cfg_we = 0;
            end
        end
    endtask

    integer t, g, i;
    initial begin
        if (!$value$plusargs("last_k=%d", last_k) || !$value$plusargs("skip=%d", skip) ||
            !$value$plusargs("stall=%d", stall) || last_k < 1 || last_k > K)
            $fatal(1, "missing or invalid runner arguments");
        check_pe_state = $test$plusargs("check_pe_state");
        if ($test$plusargs("capture_outputs")) begin
            capture_fd = $fopen("rtl_outputs.mem", "w");
            if (capture_fd == 0) $fatal(1, "cannot open output capture");
        end
        $readmemh("act.mem", activations);
        $readmemh("weight.mem", weights);
        $readmemh("exp.mem", scales);
        $readmemh("acc.mem", expected_acc);
        $readmemh("fp32.mem", expected_fp);
        for (t = 0; t < TILES; t = t+1) begin
            load_beats[t] = 0;
            for (g = 0; g < 4; g = g+1) issued[4*t+g] = 0;
        end
        repeat (4) @(negedge clk);
        rst = 0;
        if ($test$plusargs("reset_probe")) begin
            // Abort once with the first shift pending and once with output held.
            probe = 1;
            load_tile(0);
            issue_command(0, 0);
            start_drain_command();
            while (!dut.row_shift) @(negedge clk);
            reset_drain();
            issue_command(0, 0);
            start_drain_command();
            while (!out_valid) @(negedge clk);
            repeat (4) @(negedge clk);
            reset_drain();
            probe = 0;
        end
        for (i = 0; i < C; i = i+1) begin
            cfg_we = 1;
            cfg_col = CW'(i);
            cfg_exp = ($test$plusargs("scale_probe") && i == probe_channel(i%GROUPS)) ? ~scales[i] : scales[i];
            @(negedge clk);
        end
        cfg_we = 0;
        for (t = 0; t < TILES; t = t+1) begin
            load_tile(t);
            for (g = 0; g < 4; g = g+1) issue_command(t, g);
        end
        start_drain_command();
        if ($test$plusargs("scale_probe")) collide_scale_writes();
        while (done_drain == 0) @(negedge clk);
        repeat (3) @(negedge clk);
        if (!cmd_ready || (stall != 0 && directed_holds != 2*GROUPS) ||
            (stall != 0 && BEATS > 8 && input_stalls == 0))
            $fatal(1, "missing completion or backpressure coverage");
        for (t = 0; t < TILES; t = t+1) begin
            if (load_beats[t] != rows(t)) $fatal(1, "incorrect number of tile loads");
            $display("LOAD %0d %0d %0d", t, load_start[t], load_end[t]);
            for (g = 0; g < 4; g = g+1)
                $display("COMPUTE %0d %0d %0d %0d %0d", t, g, compute_start[4*t+g],
                         compute_end[4*t+g], issued[4*t+g]);
        end
        $display("DRAIN %0d %0d %0d %0d %0d", start_drain, done_drain, last_out, beat, stalls);
        $display("DRAIN_INPUT %0d %0d %0d %0d %0d", first_in, last_in, shifts, scale_loads, input_stalls);
        if (capture_fd != 0) $fclose(capture_fd);
        $display("GEMM_PASS");
        $finish;
    end

    initial begin
        repeat (500 + (TILES+1)*(30*K+160) + 24*BEATS + C) @(posedge clk);
        $fatal(1, "timeout: accepted=%0d completed=%0d outputs=%0d", accepted, completed, beat);
    end
endmodule
`default_nettype wire
