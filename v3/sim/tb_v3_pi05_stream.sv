// Stream captured pi0.5 Block 9 vectors into v3_gemm_core using the exact
// 16 GB/s (80 B/cycle) token-bucket model of v2/sim/soft16/tb_stream.sv.
`timescale 1ns/1ps
`default_nettype none

module tb_v3_pi05_stream;
    localparam integer P = 10, C = 256, LANES = 64, GROUPS = 4, BEATS = P * GROUPS;
    localparam integer IA_BITS = 8 * P, IA_WINDOW_BYTES = 16 * P, W_BYTES = C / 2;

    integer k = 768, ia_windows;
    integer gbps = 16, service, reuse_tiles = 1;
    integer tiles = 1, mode = 1, target_issues = 0, run_softmax = 0, sm_len = 1018;
    integer k_chunks = 1, qk_resident_4col = 0;
    integer expected_bypass_beats = 0, expected_sm_runs = 0, expected_sm_beats = 0;

    reg clk = 0, rst = 1;
    always #2.5 clk = ~clk;

    reg          act_we = 0, tile_bank = 0;
    reg [13:0]   ia_write_k = 0;
    reg [16*IA_BITS-1:0] act_data = 0;
    reg          weight_write = 0, weight_tile_bank = 0;
    reg [11:0]   tile_addr = 0;
    reg [4*C-1:0] weight_data = 0;

    reg          compute = 0, drain = 0, skip_enable = 1;
    reg [23:0]   compute_bank = 0;
    reg [1:0]    digit_plane = 0;
    reg [1:0]    drain_plane = 0, drain_col_tile = 0;
    reg          drain_first_accum = 0, drain_final_plane = 0, drain_softmax_en = 0;
    reg [4:0]    drain_pot_shift = 5'd6;
    reg          softmax_start = 0;

    wire cmd_ready, compute_done, drain_done, accum_done, issue_valid;
    wire bypass_valid, bypass_last;
    wire [3:0] bypass_row;
    wire [1:0] bypass_group, bypass_col_tile;
    wire [LANES*8-1:0] bypass_int8_vec;

    wire sm_out_valid, sm_out_last, sm_done;
    wire [3:0] sm_out_row;
    wire [1:0] sm_out_col_tile, sm_out_group, sm_out_sub;
    wire [16*8-1:0] sm_out_int8_vec;
    wire [15:0] sm_out_mask;

    v3_gemm_core #(
        .P(P), .C(C), .K_MAX(768),
        .ROW_DRAIN_LANES(LANES), .SM_LANES(16),
        .RESIDENT_TILES(2), .IA_WINDOW_WRITE(1), .COL_TILES(4)
    ) core (
        .clk(clk), .rst(rst),
        .act_we(act_we), .act_bank(tile_bank), .act_addr(ia_write_k), .act_data(act_data),
        .weight_we(weight_write), .weight_bank(weight_tile_bank), .weight_addr(tile_addr), .weight_data(weight_data),
        .compute(compute), .compute_bank(compute_bank), .digit_plane(digit_plane),
        .k_last(10'(k - 1)), .skip_enable(skip_enable),
        .drain(drain), .drain_plane(drain_plane), .drain_first_accum(drain_first_accum),
        .drain_final_plane(drain_final_plane), .drain_pot_shift(drain_pot_shift),
        .drain_col_tile(drain_col_tile), .drain_softmax_en(drain_softmax_en),
        .cfg_softmax_len(11'(sm_len)), .softmax_start(softmax_start),
        .cmd_ready(cmd_ready), .compute_done(compute_done), .drain_done(drain_done),
        .accum_done(accum_done), .issue_valid(issue_valid),
        .bypass_valid(bypass_valid), .bypass_ready(1'b1),
        .bypass_row(bypass_row), .bypass_group(bypass_group), .bypass_col_tile(bypass_col_tile),
        .bypass_int8_vec(bypass_int8_vec), .bypass_last(bypass_last),
        .sm_out_valid(sm_out_valid), .sm_out_ready(1'b1),
        .sm_out_row(sm_out_row), .sm_out_col_tile(sm_out_col_tile),
        .sm_out_group(sm_out_group), .sm_out_sub(sm_out_sub),
        .sm_out_int8_vec(sm_out_int8_vec), .sm_out_mask(sm_out_mask),
        .sm_out_last(sm_out_last), .sm_done(sm_done)
    );

    integer cycle = 0, first_edge = 0, issues = 0, ia_loaded = 0, w_loaded = 0, released = 0;
    integer completed_planes = 0, drained = 0, ia_writes = 0, writes = 0;
    integer bypass_beats = 0, sm_beats = 0, sm_runs = 0, sm_cycles_total = 0;
    integer act_fd, weight_fd, result_fd, no_metrics_file;
    string  act_path, weight_path;
    reg computing = 0, draining = 0, sm_busy = 0;

    always @(posedge clk) begin
        cycle = cycle + 1;
        if (compute_done) begin
            computing = 0;
            completed_planes++;
            if (qk_resident_4col) begin
                if (completed_planes % 16 == 0) released++;
            end else begin
                if (completed_planes % 4 == 0) released++;
            end
        end
        if (drain_done) begin
            draining = 0;
            drained++;
        end
        if (compute && cmd_ready) computing = 1;
        if (drain && cmd_ready) draining = 1;
        if (softmax_start) sm_busy = 1;
        if (sm_busy) sm_cycles_total++;
        if (sm_done) begin
            sm_busy = 0;
            sm_runs++;
        end
        if (act_we) begin
            ia_writes++;
            if (ia_writes % ia_windows == 0) ia_loaded++;
        end
        if (weight_write) begin
            writes++;
            if (qk_resident_4col) begin
                if (writes % (4 * k) == 0) w_loaded++;
            end else begin
                if (writes % k == 0) w_loaded++;
            end
        end
        if (issue_valid) issues++;
        if (!rst && bypass_valid) bypass_beats++;
        if (!rst && sm_out_valid) sm_beats++;
    end

    task automatic fill_banks;
        integer ia_tile, ia_win, w_group, w_row, credit, w_groups, ia_total, w_rows_per_grp, lane;
        reg [IA_BITS-1:0] ia_row;
        reg want_ia, want_w, ia_urgent;
        ia_tile = 0; ia_win = 0; w_group = 0; w_row = 0;
        ia_total       = qk_resident_4col ? (tiles / 4) : tiles;
        w_groups       = qk_resident_4col ? 1           : (tiles / reuse_tiles);
        w_rows_per_grp = qk_resident_4col ? (4 * k)     : k;
        credit = 0;
        first_edge = cycle + 1;
        while (ia_tile < ia_total || w_group < w_groups) begin
            want_ia = (ia_tile < ia_total) && (ia_tile < released + 2);
            want_w  = (w_group < w_groups) && (w_group < 2 || released >= (w_group - 1) * reuse_tiles);
            if (!want_ia && !want_w) begin
                credit = 0;
                @(negedge clk);
            end else begin
                credit = credit + service;
                ia_urgent = want_ia && (!want_w || ia_tile < w_group * reuse_tiles ||
                            (ia_tile == w_group * reuse_tiles &&
                             (ia_win * 16 <= w_row || credit >= IA_WINDOW_BYTES + W_BYTES)));
                if (want_ia && credit >= IA_WINDOW_BYTES &&
                    (ia_urgent || credit >= IA_WINDOW_BYTES + W_BYTES)) begin
                    tile_bank = ia_tile % 2;
                    ia_write_k = ia_win * 16;
                    act_data = '0;
                    for (lane = 0; lane < 16 && ia_win * 16 + lane < k; lane++) begin
                        if ($fscanf(act_fd, "%h", ia_row) != 1) $fatal(1, "short IA stream");
                        act_data[IA_BITS*lane +: IA_BITS] = ia_row;
                    end
                    act_we = 1;
                    ia_win++;
                    if (ia_win == ia_windows) begin
                        ia_win = 0;
                        ia_tile++;
                    end
                    credit -= IA_WINDOW_BYTES;
                end
                if (want_w && credit >= W_BYTES && (!ia_urgent || act_we)) begin
                    weight_tile_bank = w_group % 2;
                    if ($fscanf(weight_fd, "%h", weight_data) != 1) $fatal(1, "short W stream");
                    tile_addr = 12'(w_row);
                    weight_write = 1;
                    w_row++;
                    if (w_row == w_rows_per_grp) begin
                        w_row = 0;
                        w_group++;
                    end
                    credit -= W_BYTES;
                end
                want_ia = (ia_tile < ia_total) && (ia_tile < released + 2);
                credit = credit % ((ia_tile < ia_total && (want_ia || w_group == w_groups)) ? IA_WINDOW_BYTES : W_BYTES);
                @(negedge clk);
                act_we = 0;
                weight_write = 0;
            end
        end
    endtask

    task automatic run_core;
        integer t, g, m_grp, ct, kc;
        if (qk_resident_4col) begin
            // Same-M 4-column-tile resident QK schedule: all 4 N-col-tiles (128 KiB) reside in
            // weight bank 0 at base offsets 0, k, 2k, 3k; each M-group loads IA once, computes
            // all 4 col-tiles of the SAME 10 rows, then launches ping-pong Softmax.
            for (m_grp = 0; m_grp < tiles / 4; m_grp++) begin
                while (ia_loaded <= m_grp || w_loaded < 1) @(negedge clk);
                for (ct = 0; ct < 4; ct++) begin
                    for (g = 0; g < 4; g++) begin
                        compute_bank = {1'b0, 1'(m_grp % 2), 12'(ct * k), 10'd0};
                        compute = 1;
                        digit_plane = g[1:0];
                        @(posedge clk);
                        while (!cmd_ready) @(posedge clk);
                        @(negedge clk);
                        compute = 0;

                        drain = 1;
                        drain_plane = g[1:0];
                        drain_first_accum = (g == 0);
                        drain_final_plane = (g == 3);
                        drain_col_tile = ct[1:0];
                        drain_softmax_en = run_softmax[0];
                        @(posedge clk);
                        while (!cmd_ready) @(posedge clk);
                        @(negedge clk);
                        drain = 0;
                    end
                end
                if (run_softmax) begin
                    while (drained < 16 * (m_grp + 1)) @(negedge clk);
                    repeat (4) @(negedge clk);
                    while (sm_busy) @(negedge clk);
                    softmax_start = 1;
                    @(negedge clk);
                    softmax_start = 0;
                end
            end
        end else begin
            for (t = 0; t < tiles; t++) begin
                kc = t % k_chunks;
                while (ia_loaded <= t || w_loaded <= t / reuse_tiles) @(negedge clk);
                for (g = 0; g < 4; g++) begin
                    compute_bank = {1'((t / reuse_tiles) % 2), 1'(t % 2), 12'd0, 10'd0};
                    compute = 1;
                    digit_plane = g[1:0];
                    @(posedge clk);
                    while (!cmd_ready) @(posedge clk);
                    @(negedge clk);
                    compute = 0;

                    // Issue snapshot drain into 24-bit Psum BRAM (+ PoT requant on final K-chunk plane 3)
                    drain = 1;
                    drain_plane = g[1:0];
                    drain_first_accum = (kc == 0) && (g == 0);
                    drain_final_plane = (kc == k_chunks - 1) && (g == 3);
                    drain_col_tile = 2'(t % 4);
                    drain_softmax_en = run_softmax[0];
                    @(posedge clk);
                    while (!cmd_ready) @(posedge clk);
                    @(negedge clk);
                    drain = 0;
                end
                if (run_softmax && ((t % 4) == 3)) begin
                    while (drained < 4 * (t + 1)) @(negedge clk);
                    repeat (4) @(negedge clk);
                    while (sm_busy) @(negedge clk);
                    softmax_start = 1;
                    @(negedge clk);
                    softmax_start = 0;
                end
            end
        end
    endtask

    initial begin
        if (!$value$plusargs("tiles=%d", tiles) ||
            !$value$plusargs("skip=%d", mode) ||
            !$value$plusargs("issues=%d", target_issues))
            $fatal(1, "missing required plusargs");
        if (!$value$plusargs("k=%d", k)) k = 768;
        if (!$value$plusargs("gbps=%d", gbps)) gbps = 16;
        if (!$value$plusargs("reuse_tiles=%d", reuse_tiles)) reuse_tiles = 1;
        if (!$value$plusargs("softmax=%d", run_softmax)) run_softmax = 0;
        if (!$value$plusargs("k_chunks=%d", k_chunks)) k_chunks = 1;
        if (!$value$plusargs("qk_resident_4col=%d", qk_resident_4col)) qk_resident_4col = 0;
        ia_windows = (k + 15) / 16;
        service = 5 * gbps;
        if (service > IA_WINDOW_BYTES + W_BYTES) service = IA_WINDOW_BYTES + W_BYTES;
        expected_bypass_beats = run_softmax ? 0 : (tiles / k_chunks) * BEATS;
        expected_sm_runs      = run_softmax ? (tiles / 4) : 0;
        expected_sm_beats     = run_softmax ? (tiles / 4) * 640 : 0;

        act_path = "act.mem";
        weight_path = "weight.mem";
        no_metrics_file = 0;
        void'($value$plusargs("act_file=%s", act_path));
        void'($value$plusargs("weight_file=%s", weight_path));
        void'($value$plusargs("no_metrics_file=%d", no_metrics_file));

        act_fd = $fopen(act_path, "r");
        weight_fd = $fopen(weight_path, "r");
        if (!act_fd || !weight_fd) $fatal(1, "failed to open act or weight mem");

        skip_enable = mode[0];
        repeat (24) @(negedge clk);
        rst = 0;
        fork
            fill_banks();
            run_core();
        join
        while (drained < 4 * tiles) @(negedge clk);
        if (run_softmax) begin
            while (sm_runs < expected_sm_runs || sm_beats < expected_sm_beats) @(negedge clk);
        end else begin
            while (bypass_beats < expected_bypass_beats) @(negedge clk);
        end
        if (issues != target_issues)
            $fatal(1, "issue count mismatch: got %0d expected %0d", issues, target_issues);
        if (!run_softmax && bypass_beats != expected_bypass_beats)
            $fatal(1, "bypass_beats mismatch: got %0d expected %0d", bypass_beats, expected_bypass_beats);
        if (run_softmax && sm_beats != expected_sm_beats)
            $fatal(1, "sm_beats mismatch: got %0d expected %0d", sm_beats, expected_sm_beats);

        if (!no_metrics_file) begin
            result_fd = $fopen("v3_metrics.txt", "w");
            $fdisplay(result_fd, "%0d %0d %0d %0d %0d %0d",
                      cycle - first_edge + 1, issues, bypass_beats, sm_beats, sm_runs, sm_cycles_total);
            $fclose(result_fd);
        end
        $display("V3_BW_PASS cycles=%0d issues=%0d bypass_beats=%0d sm_beats=%0d sm_runs=%0d sm_cycles=%0d",
                 cycle - first_edge + 1, issues, bypass_beats, sm_beats, sm_runs, sm_cycles_total);
        $finish;
    end
endmodule

`default_nettype wire
