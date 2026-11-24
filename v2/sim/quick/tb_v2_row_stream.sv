// Replay consecutive output tiles against one live row-drain core. Inputs are
// compact K-row streams; only timing for the two resident banks is kept here.
`timescale 1ns/1ps
`default_nettype none
module tb_v2_row_stream;
    localparam P=`TB_P, C=`TB_C, K_MAX=`TB_K, L=`TB_LANES;
    localparam KW=(K_MAX>1)?$clog2(K_MAX):1, CW=(C>1)?$clog2(C):1;
    localparam RW=(P>1)?$clog2(P):1, GROUPS=(C+L-1)/L, BEATS=P*GROUPS;

    reg clk = 0, rst = 1;
    always #2.5 clk = ~clk;
    reg act_we = 0, act_bank = 0;
    reg [KW-1:0] act_addr = 0;
    reg [P*8-1:0] act_data = 0;
    reg [C*4-1:0] weight_data = 0;
    reg cfg_we = 0;
    reg [CW-1:0] cfg_col = 0;
    reg compute = 0, compute_bank = 0, first_tile = 0, drain = 0, skip_enable = 0;
    reg [KW-1:0] k_last = 0;
    reg [1:0] digit_plane = 0;
    wire compute_done, drain_done, cmd_ready, issue_valid, out_valid, out_last;
    wire [RW-1:0] out_row;
    wire [CW-1:0] out_col;
    wire [L-1:0] out_lane_mask;
    wire [32*L-1:0] out_acc_vec, out_fp32_vec;
    v2_gemm_core #(.P(P), .C(C), .K_MAX(K_MAX), .ROW_DRAIN_LANES(L)) dut (
        .weight_we(act_we), .weight_bank(act_bank), .weight_addr(act_addr),
        .cfg_exp(7'sd0), .weight_code(digit_plane), .out_ready(1'b1),
        .out_acc(), .out_fp32(), .*
    );

    integer num_tiles, k, skip;
    integer act_fd, weight_fd, result_fd, metrics_fd;
    integer cycle = 0, idle_cycles = 0;
    // These counters advance on observed edges, not when the driver intends
    // to send a command. Bank ownership passes to the writer after plane 3.
    integer loaded = 0, released = 0, drained = 0;
    integer bank_load_start [0:1], bank_load_end [0:1];
    integer next_write_addr = 0;
    integer active_tile = -1, tile_load_start, tile_load_end;
    integer starts [0:3], dones [0:3], issues [0:3];
    integer accepted = 0, completed = 0;
    integer drain_start = 0, last_out, beats, shifts, scale_loads, pe_stalls;

    task automatic write_operands;
        integer t, row;
        begin
            for (t=0; t<num_tiles; t=t+1) begin
                while (t >= released+2) @(negedge clk);
                act_bank = t[0];
                for (row=0; row<k; row=row+1) begin
                    if ($fscanf(act_fd, "%h", act_data) != 1)
                        $fatal(1, "bad activation at tile %0d K=%0d", t, row);
                    if ($fscanf(weight_fd, "%h", weight_data) != 1)
                        $fatal(1, "bad weight at tile %0d K=%0d", t, row);
                    act_we = 1;
                    act_addr = KW'(row);
                    @(negedge clk);
                end
                act_we = 0;
            end
        end
    endtask

    task automatic command_tiles;
        integer t, g;
        begin
            for (t=0; t<num_tiles; t=t+1) begin
                while (loaded <= t) @(negedge clk);
                for (g=0; g<4; g=g+1) begin
                    while (!cmd_ready) @(negedge clk);
                    compute_bank = t[0];
                    first_tile = (g == 0);
                    digit_plane = 2'(g);
                    compute = 1;
                    @(negedge clk);
                    compute = 0;
                end
                while (!cmd_ready) @(negedge clk);
                drain = 1;
                @(negedge clk);
                drain = 0;
            end
        end
    endtask

    // Monitor one clock domain. Handle completion before acceptance: a
    // drain_done/compute or a compute_done/next command can share an edge.
    integer g, lane, slot, channel;
    always @(posedge clk) begin
        cycle = cycle+1;
        if (!rst) begin
            if (act_we || cfg_we || compute_done || drain_done || issue_valid || out_valid)
                idle_cycles = 0;
            else
                idle_cycles = idle_cycles+1;
            if (idle_cycles > 2*K_MAX + BEATS + 100)
                $fatal(1, "timeout after %0d loads, %0d releases, %0d drains", loaded, released, drained);

            if (act_we) begin
                if (loaded >= num_tiles || loaded >= released+2 ||
                    act_bank !== loaded[0] || act_addr !== KW'(next_write_addr))
                    $fatal(1, "bank ownership/address violation at tile %0d, K=%0d", loaded, next_write_addr);
                if (next_write_addr == 0) bank_load_start[act_bank] = cycle;
                bank_load_end[act_bank] = cycle;
                if (next_write_addr == k-1) begin
                    loaded = loaded+1;
                    next_write_addr = 0;
                end else next_write_addr = next_write_addr+1;
            end

            if (drain_done) begin
                if (active_tile != drained || drain_start == 0 || last_out != cycle-1 ||
                    beats != BEATS || shifts != BEATS || scale_loads != GROUPS)
                    $fatal(1, "bad drain_done tile %0d at cycle %0d", drained, cycle);
                $fwrite(metrics_fd, "TILE %0d %0d %0d %0d", active_tile, active_tile%2,
                        tile_load_start, tile_load_end);
                for (g=0; g<4; g=g+1)
                    $fwrite(metrics_fd, " %0d %0d %0d", starts[g], dones[g], issues[g]);
                $fdisplay(metrics_fd, " %0d %0d %0d %0d %0d %0d %0d",
                          drain_start, last_out, cycle, beats, shifts, scale_loads, pe_stalls);
                $fflush(metrics_fd); // Expose completed tiles during a long VCS run.
                drained = drained+1;
                active_tile = -1;
                drain_start = 0;
            end

            if (compute_done) begin
                if (active_tile < 0 || completed >= accepted)
                    $fatal(1, "unexpected compute_done at cycle %0d", cycle);
                dones[completed] = cycle;
                completed = completed+1;
                if (completed == 4) released = released+1;
            end
            if (compute && cmd_ready) begin
                if (first_tile) begin
                    if (active_tile != -1 || drained >= loaded || compute_bank !== drained[0] ||
                        bank_load_end[compute_bank] >= cycle)
                        $fatal(1, "compute before tile load/drain completion at cycle %0d", cycle);
                    active_tile = drained;
                    tile_load_start = bank_load_start[compute_bank];
                    tile_load_end = bank_load_end[compute_bank];
                    accepted = 0;
                    completed = 0;
                end
                if (active_tile < 0 || accepted != completed || accepted >= 4 ||
                    digit_plane !== 2'(accepted) || compute_bank !== active_tile[0])
                    $fatal(1, "invalid plane/bank at cycle %0d", cycle);
                starts[accepted] = cycle;
                issues[accepted] = 0;
                accepted = accepted+1;
            end
            if (issue_valid) begin
                if (accepted != completed+1) $fatal(1, "issue outside compute at cycle %0d", cycle);
                issues[completed] = issues[completed]+1;
            end
            if (drain && cmd_ready) begin
                if (active_tile < 0 || completed != 4 || drain_start != 0)
                    $fatal(1, "unexpected drain at cycle %0d", cycle);
                drain_start = cycle;
                beats = 0;
                shifts = 0;
                scale_loads = 0;
                pe_stalls = 0;
                last_out = 0;
            end
            if (dut.row_shift) shifts = shifts+1;
            if (dut.g_row_drain.u_row_drain.load_scale) scale_loads = scale_loads+1;
            if (dut.g_row_drain.u_row_drain.pe_valid && !dut.g_row_drain.u_row_drain.dequant_ready)
                pe_stalls = pe_stalls+1;

            if (out_valid) begin // out_ready is tied high throughout this workload.
                slot = beats/P;
                if (drain_start == 0 || beats >= BEATS || out_col !== CW'(slot) ||
                    out_row !== RW'(P-1-beats%P) || out_last !== (beats==BEATS-1))
                    $fatal(1, "invalid drain token tile %0d beat %0d", active_tile, beats);
                for (lane=0; lane<L; lane=lane+1) begin
                    channel = lane*GROUPS + slot;
                    if (out_lane_mask[lane] !== (channel < C))
                        $fatal(1, "bad lane mask tile %0d beat %0d lane %0d", active_tile, beats, lane);
                    if (out_lane_mask[lane])
                        $fdisplay(result_fd, "%0d %0d %0d %08h %08h", active_tile, out_row,
                                  channel, out_acc_vec[32*lane+:32], out_fp32_vec[32*lane+:32]);
                    else if ({out_acc_vec[32*lane+:32], out_fp32_vec[32*lane+:32]} !== 64'b0)
                        $fatal(1, "nonzero padding tile %0d beat %0d lane %0d", active_tile, beats, lane);
                end
                beats = beats+1;
                last_out = cycle;
            end
        end
    end

    integer col;
    initial begin
        if (!$value$plusargs("tiles=%d", num_tiles) || num_tiles < 1 ||
            !$value$plusargs("last_k=%d", k) || k < 1 || k > K_MAX ||
            !$value$plusargs("skip=%d", skip) || (skip != 0 && skip != 1))
            $fatal(1, "expected +tiles=count +last_k=K +skip=0|1");
        act_fd = $fopen("act.mem", "r");
        weight_fd = $fopen("weight.mem", "r");
        result_fd = $fopen("rtl_outputs.mem", "w");
        metrics_fd = $fopen("tile_metrics.txt", "w");
        if (act_fd == 0 || weight_fd == 0 || result_fd == 0 || metrics_fd == 0)
            $fatal(1, "could not open stream input/output files");
        repeat (4) @(negedge clk);
        rst = 0;
        for (col=0; col<C; col=col+1) begin
            cfg_we = 1;
            cfg_col = CW'(col);
            @(negedge clk);
        end
        cfg_we = 0;
        k_last = KW'(k-1);
        skip_enable = (skip == 1);
        fork
            write_operands();
            command_tiles();
        join
        while (drained < num_tiles) @(negedge clk);
        $fclose(act_fd);
        $fclose(weight_fd);
        $fclose(result_fd);
        $fclose(metrics_fd);
        $display("GEMM_PASS");
        $finish;
    end
endmodule
`default_nettype wire
