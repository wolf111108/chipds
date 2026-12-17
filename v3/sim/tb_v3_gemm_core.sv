`timescale 1ns/1ps
`default_nettype none

module tb_v3_gemm_core;
    localparam integer P = 10;
    localparam integer C = 256;
    localparam integer K_MAX = 768;
    localparam integer LANES = 64;
    localparam integer GROUPS = 4;
    localparam integer SM_LANES = 16;

    reg clk = 1'b0;
    always #2.5 clk = ~clk;

    reg         rst = 1'b1;
    reg         act_we = 1'b0;
    reg [0:0]   act_bank = 1'b0;
    reg [13:0]  act_addr = 14'd0;
    reg [1279:0] act_data = 1280'd0;
    reg         weight_we = 1'b0;
    reg [0:0]   weight_bank = 1'b0;
    reg [11:0]  weight_addr = 12'd0;
    reg [1023:0] weight_data = 1024'd0;

    reg         compute = 1'b0;
    reg [23:0]  compute_bank = 24'd0;
    reg [1:0]   digit_plane = 2'd0;
    reg [9:0]   k_last = 10'd0;
    reg         skip_enable = 1'b1;

    reg         drain = 1'b0;
    reg [1:0]   drain_plane = 2'd0;
    reg         drain_first_accum = 1'b0;
    reg         drain_final_plane = 1'b0;
    reg [4:0]   drain_pot_shift = 5'd0;
    reg [1:0]   drain_col_tile = 2'd0;
    reg         drain_softmax_en = 1'b0;

    reg [10:0]  cfg_softmax_len = 11'd1018;
    reg         softmax_start = 1'b0;

    wire        cmd_ready, compute_done, drain_done, accum_done, issue_valid;
    wire        bypass_valid, bypass_last;
    reg         bypass_ready = 1'b1;
    wire [3:0]  bypass_row;
    wire [1:0]  bypass_group, bypass_col_tile;
    wire [511:0] bypass_int8_vec;

    wire        sm_out_valid, sm_out_last, sm_done;
    reg         sm_out_ready = 1'b1;
    wire [3:0]  sm_out_row;
    wire [1:0]  sm_out_col_tile, sm_out_group, sm_out_sub;
    wire [127:0] sm_out_int8_vec;
    wire [15:0] sm_out_mask;

    v3_gemm_core #(
        .P(P), .C(C), .K_MAX(K_MAX),
        .ROW_DRAIN_LANES(LANES), .SM_LANES(SM_LANES),
        .RESIDENT_TILES(2), .IA_WINDOW_WRITE(1), .COL_TILES(4)
    ) dut (
        .clk(clk), .rst(rst),
        .act_we(act_we), .act_bank(act_bank), .act_addr(act_addr), .act_data(act_data),
        .weight_we(weight_we), .weight_bank(weight_bank), .weight_addr(weight_addr), .weight_data(weight_data),
        .compute(compute), .compute_bank(compute_bank), .digit_plane(digit_plane),
        .k_last(k_last), .skip_enable(skip_enable),
        .drain(drain), .drain_plane(drain_plane), .drain_first_accum(drain_first_accum),
        .drain_final_plane(drain_final_plane), .drain_pot_shift(drain_pot_shift),
        .drain_col_tile(drain_col_tile), .drain_softmax_en(drain_softmax_en),
        .cfg_softmax_len(cfg_softmax_len), .softmax_start(softmax_start),
        .cmd_ready(cmd_ready), .compute_done(compute_done), .drain_done(drain_done),
        .accum_done(accum_done), .issue_valid(issue_valid),
        .bypass_valid(bypass_valid), .bypass_ready(bypass_ready),
        .bypass_row(bypass_row), .bypass_group(bypass_group), .bypass_col_tile(bypass_col_tile),
        .bypass_int8_vec(bypass_int8_vec), .bypass_last(bypass_last),
        .sm_out_valid(sm_out_valid), .sm_out_ready(sm_out_ready),
        .sm_out_row(sm_out_row), .sm_out_col_tile(sm_out_col_tile),
        .sm_out_group(sm_out_group), .sm_out_sub(sm_out_sub),
        .sm_out_int8_vec(sm_out_int8_vec), .sm_out_mask(sm_out_mask),
        .sm_out_last(sm_out_last), .sm_done(sm_done)
    );

    // Stimulus & golden memories loaded from Python generator
    reg [1279:0] t1_ia_win [0:3];     // Test 1: K=64 -> 4 windows of 16 K
    reg [1023:0] t1_w_row  [0:63];    // Test 1: 64 rows of 256 W4
    reg signed [7:0] t1_gold [0:P*C-1];

    reg [1279:0] t2_ia_win [0:1];     // Test 2: K=32 -> 2 windows of 16 K
    reg [1023:0] t2_w_row  [0:127];   // Test 2: 4 col_tiles x 32 K rows
    reg signed [7:0] t2_gold [0:P*1024-1];

    reg signed [7:0] t1_obs  [0:P*C-1];
    reg signed [7:0] t2_obs  [0:P*1024-1];
    integer t1_beats = 0, t2_beats = 0, t3_beats = 0, t4_beats = 0;
    integer t1_err = 0, t2_err = 0, t2_mask_err = 0, t3_err = 0, t4_err = 0;
    reg     bp_enable = 1'b0;
    integer bp_stall_cnt = 0;
    integer bp_cyc = 0;

    // Periodic mid-stream + 5-cycle last-beat backpressure generator for TEST 3
    always @(posedge clk) begin
        if (rst || !bp_enable) begin
            sm_out_ready <= 1'b1;
            bp_stall_cnt <= 0;
            bp_cyc <= 0;
        end else begin
            bp_cyc <= bp_cyc + 1;
            if (sm_out_valid && sm_out_last && bp_stall_cnt < 5) begin
                sm_out_ready <= 1'b0;
                bp_stall_cnt <= bp_stall_cnt + 1;
            end else if (sm_out_valid && sm_out_last && bp_stall_cnt >= 5) begin
                sm_out_ready <= 1'b1;
            end else begin
                sm_out_ready <= (bp_cyc % 5 != 0);
            end
        end
    end

    // Capture outputs continuously
    always @(posedge clk) begin
        if (!rst && bypass_valid && bypass_ready) begin
            integer j;
            for (j = 0; j < LANES; j = j + 1) begin
                t1_obs[bypass_row * C + j * GROUPS + bypass_group] <= $signed(bypass_int8_vec[j*8 +: 8]);
            end
            t1_beats <= t1_beats + 1;
        end
        if (!rst && sm_out_valid && sm_out_ready) begin
            integer k, cglob;
            for (k = 0; k < SM_LANES; k = k + 1) begin
                cglob = sm_out_col_tile * C + (sm_out_sub * SM_LANES + k) * GROUPS + sm_out_group;
                if (cglob < 1018) begin
                    if (!sm_out_mask[k]) t2_mask_err <= t2_mask_err + 1;
                    t2_obs[sm_out_row * 1024 + cglob] <= $signed(sm_out_int8_vec[k*8 +: 8]);
                end else begin
                    if (sm_out_mask[k]) t2_mask_err <= t2_mask_err + 1;
                end
            end
            t2_beats <= t2_beats + 1;
        end
    end

    task automatic do_compute(input [23:0] bank_cfg, input [1:0] pl, input [9:0] kl);
        begin
            while (!cmd_ready) @(posedge clk);
            compute <= 1'b1;
            compute_bank <= bank_cfg;
            digit_plane <= pl;
            k_last <= kl;
            skip_enable <= 1'b1;
            @(posedge clk);
            compute <= 1'b0;
            while (!compute_done) @(posedge clk);
        end
    endtask

    task automatic do_drain(
        input [1:0] pl, input first_a, input final_p,
        input [4:0] sh, input [1:0] ct, input sm_en
    );
        begin
            // Assert drain before sampling cmd_ready (matches v2_gemm_core combinational cmd_ready)
            drain <= 1'b1;
            drain_plane <= pl;
            drain_first_accum <= first_a;
            drain_final_plane <= final_p;
            drain_pot_shift <= sh;
            drain_col_tile <= ct;
            drain_softmax_en <= sm_en;
            @(posedge clk);
            while (!cmd_ready) @(posedge clk);
            drain <= 1'b0;
        end
    endtask

    initial begin
        #2000000;
        $fatal(1, "WATCHDOG TIMEOUT at t=%0t t1_beats=%0d t2_beats=%0d", $time, t1_beats, t2_beats);
    end

    integer idx, kt, pl, ct, cyc_sm_start, cyc_sm_end, cycle_cnt;
    always @(posedge clk) cycle_cnt <= rst ? 0 : (cycle_cnt + 1);

    initial begin
        $readmemh("t1_ia.mem",   t1_ia_win);
        $readmemh("t1_w.mem",    t1_w_row);
        $readmemh("t1_gold.mem", t1_gold);
        $readmemh("t2_ia.mem",   t2_ia_win);
        $readmemh("t2_w.mem",    t2_w_row);
        $readmemh("t2_gold.mem", t2_gold);

        repeat (6) @(posedge clk);
        rst <= 1'b0;
        repeat (2) @(posedge clk);

        // ============================================================
        // TEST 1: Linear GEMM Bypass (2 K-tiles x 4 planes -> PoT >>6 -> INT8)
        // ============================================================
        for (idx = 0; idx < 4; idx = idx + 1) begin
            act_we <= 1'b1; act_bank <= 1'b0; act_addr <= idx * 16; act_data <= t1_ia_win[idx];
            @(posedge clk);
        end
        act_we <= 1'b0;
        for (idx = 0; idx < 64; idx = idx + 1) begin
            weight_we <= 1'b1; weight_bank <= 1'b0; weight_addr <= idx; weight_data <= t1_w_row[idx];
            @(posedge clk);
        end
        weight_we <= 1'b0;
        @(posedge clk);

        for (kt = 0; kt < 2; kt = kt + 1) begin
            for (pl = 0; pl < 4; pl = pl + 1) begin
                // {w_bank[23], a_bank[22], w_base[21:10], a_win_base[9:0]}
                do_compute({1'b0, 1'b0, 12'(kt * 32), 10'(kt * 2)}, pl[1:0], 10'd31);
                do_drain(pl[1:0], (kt == 0 && pl == 0), (kt == 1 && pl == 3), 5'd6, 2'd0, 1'b0);
            end
        end
        while (t1_beats < 40) @(posedge clk);
        repeat (4) @(posedge clk);

        for (idx = 0; idx < P * C; idx = idx + 1) begin
            if (t1_obs[idx] !== t1_gold[idx]) begin
                if (t1_err < 10)
                    $display("T1 MISMATCH idx=%0d (r=%0d c=%0d): obs=%0d gold=%0d",
                             idx, idx / C, idx % C, t1_obs[idx], t1_gold[idx]);
                t1_err = t1_err + 1;
            end
        end
        $display("[TEST 1: Linear GEMM 2-Ktile x 4-plane PoT->INT8 Bypass] beats=%0d errors=%0d",
                 t1_beats, t1_err);

        // ============================================================
        // TEST 2: QK + On-Chip Softmax (4 col_tiles, N_seq=1018, PoT >>5)
        // ============================================================
        for (idx = 0; idx < 2; idx = idx + 1) begin
            act_we <= 1'b1; act_bank <= 1'b1; act_addr <= idx * 16; act_data <= t2_ia_win[idx];
            @(posedge clk);
        end
        act_we <= 1'b0;
        for (idx = 0; idx < 128; idx = idx + 1) begin
            weight_we <= 1'b1; weight_bank <= 1'b1; weight_addr <= idx; weight_data <= t2_w_row[idx];
            @(posedge clk);
        end
        weight_we <= 1'b0;
        @(posedge clk);

        for (ct = 0; ct < 4; ct = ct + 1) begin
            for (pl = 0; pl < 4; pl = pl + 1) begin
                do_compute({1'b1, 1'b1, 12'(ct * 32), 10'd0}, pl[1:0], 10'd31);
                do_drain(pl[1:0], (pl == 0), (pl == 3), 5'd5, ct[1:0], 1'b1);
            end
            // Wait for final drain of this column tile to finish writing INT8 Output Buffer
            repeat (2) @(posedge clk);
            while (!drain_done) @(posedge clk);
            repeat (4) @(posedge clk);
        end

        // Launch 16-lane multiplier-free Softmax over all 10 rows x 1,018 cols
        cyc_sm_start = cycle_cnt;
        softmax_start <= 1'b1;
        @(posedge clk);
        softmax_start <= 1'b0;
        while (!sm_done) @(posedge clk);
        @(posedge clk);
        cyc_sm_end = cycle_cnt;

        for (idx = 0; idx < P; idx = idx + 1) begin
            integer c_i;
            for (c_i = 0; c_i < 1018; c_i = c_i + 1) begin
                if (t2_obs[idx * 1024 + c_i] !== t2_gold[idx * 1024 + c_i]) begin
                    if (t2_err < 10)
                        $display("T2 MISMATCH r=%0d c=%0d: obs=%0d gold=%0d",
                                 idx, c_i, t2_obs[idx * 1024 + c_i], t2_gold[idx * 1024 + c_i]);
                    t2_err = t2_err + 1;
                end
            end
        end
        $display("[TEST 2: QK 4-col-tile + 16-lane On-Chip Softmax (N=1018)] beats=%0d sm_cycles=%0d errors=%0d mask_err=%0d",
                 t2_beats, cyc_sm_end - cyc_sm_start, t2_err, t2_mask_err);

        // ============================================================
        // TEST 3: Consecutive Bank 1 -> Bank 0 Softmax with Mid-Stream & 5-Cycle Last-Beat Backpressure
        // (Verifies sec 3.4 bank-1 rows 4..9 addressing & sec 3.5a last-beat backpressure handshake)
        // ============================================================
        begin
            integer rnd, c_i, beats_before;
            for (rnd = 0; rnd < 2; rnd = rnd + 1) begin
                for (idx = 0; idx < P * 1024; idx = idx + 1)
                    t2_obs[idx] = -8'sd128;
                for (ct = 0; ct < 4; ct = ct + 1) begin
                    for (pl = 0; pl < 4; pl = pl + 1) begin
                        do_compute({1'b1, 1'b1, 12'(ct * 32), 10'd0}, pl[1:0], 10'd31);
                        do_drain(pl[1:0], (pl == 0), (pl == 3), 5'd5, ct[1:0], 1'b1);
                    end
                    repeat (2) @(posedge clk);
                    while (!drain_done) @(posedge clk);
                    repeat (4) @(posedge clk);
                end
                beats_before = t2_beats;
                bp_enable <= (rnd == 0); // Round 0 = Bank 1 with heavy mid-stream + 5-cycle last-beat backpressure
                softmax_start <= 1'b1;
                @(posedge clk);
                softmax_start <= 1'b0;
                while (!sm_done) @(posedge clk);
                @(posedge clk);
                bp_enable <= 1'b0;
                if (t2_beats - beats_before != 640) begin
                    $display("T3 ROUND %0d BEAT COUNT MISMATCH: got %0d expected 640", rnd, t2_beats - beats_before);
                    t3_err = t3_err + 1;
                end
                for (idx = 0; idx < P; idx = idx + 1) begin
                    for (c_i = 0; c_i < 1018; c_i = c_i + 1) begin
                        if (t2_obs[idx * 1024 + c_i] !== t2_gold[idx * 1024 + c_i]) begin
                            if (t3_err < 10)
                                $display("T3 ROUND %0d MISMATCH r=%0d c=%0d: obs=%0d gold=%0d",
                                         rnd, idx, c_i, t2_obs[idx * 1024 + c_i], t2_gold[idx * 1024 + c_i]);
                            t3_err = t3_err + 1;
                        end
                    end
                end
                t3_beats = t3_beats + (t2_beats - beats_before);
            end
        end
        $display("[TEST 3: Bank 1 -> Bank 0 Swap + Mid/Last-Beat Backpressure] beats=%0d errors=%0d mask_err=%0d",
                 t3_beats, t3_err, t2_mask_err);

        // ============================================================
        // TEST 4: 5-bit PoT Shift sh=16 Boundary (Verifies sec 3.6 no silent wrap to sh=0)
        // ============================================================
        begin
            integer beats_before;
            beats_before = t1_beats;
            for (kt = 0; kt < 2; kt = kt + 1) begin
                for (pl = 0; pl < 4; pl = pl + 1) begin
                    do_compute({1'b0, 1'b0, 12'(kt * 32), 10'(kt * 2)}, pl[1:0], 10'd31);
                    do_drain(pl[1:0], (kt == 0 && pl == 0), (kt == 1 && pl == 3), 5'd16, 2'd0, 1'b0);
                end
            end
            while (t1_beats - beats_before < 40) @(posedge clk);
            repeat (4) @(posedge clk);
            t4_beats = t1_beats - beats_before;
            for (idx = 0; idx < P * C; idx = idx + 1) begin
                // K=64 -> |ACC| <= 65536 = 2^16, so >>16 MUST lie in [-1, +1] (sh=0 wrap would saturate to +/-127)
                if (t1_obs[idx] > 8'sd1 || t1_obs[idx] < -8'sd1) begin
                    if (t4_err < 10)
                        $display("T4 sh=16 WRAP/MISMATCH idx=%0d: obs=%0d", idx, t1_obs[idx]);
                    t4_err = t4_err + 1;
                end
            end
        end
        $display("[TEST 4: 5-bit PoT Shift sh=16 Boundary] beats=%0d errors=%0d", t4_beats, t4_err);

        if (t1_err == 0 && t2_err == 0 && t2_mask_err == 0 && t3_err == 0 && t4_err == 0 &&
            t1_beats == 80 && t2_beats == 1920 && t3_beats == 1280 && t4_beats == 40)
            $display("V3_SIM_PASS");
        else
            $fatal(1, "V3_SIM_FAIL: t1_err=%0d t2_err=%0d t3_err=%0d t4_err=%0d mask_err=%0d",
                   t1_err, t2_err, t3_err, t4_err, t2_mask_err);
        $finish;
    end
endmodule

`default_nettype wire
