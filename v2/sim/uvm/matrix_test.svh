// File: matrix_test.svh
// Author: wolf111108
// EN: External scheduler BFM and paired, reproducible dense/sparse scenarios.
// 中文：模拟核外调度；在相同输入上运行密集与稀疏两组测试。
class matrix_test extends uvm_test;
    `uvm_component_utils(matrix_test)
    localparam int TILES = 3;
    virtual matrix_if vif;
    matrix_scoreboard scoreboard;
    bit [P*8-1:0] a_words[TILES][K_MAX];
    bit [C*4-1:0] w_words[TILES][K_MAX];
    bit signed [6:0] scales[C];
    int lengths[TILES];
    int pairs = 6;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual matrix_if)::get(this, "", "pins", vif))
            `uvm_fatal("CONFIG", "Missing virtual interface")
        scoreboard = matrix_scoreboard::type_id::create("scoreboard", this);
        scoreboard.vif = vif;
        void'($value$plusargs("PAIRS=%d", pairs));
        if (pairs < 2) `uvm_fatal("CONFIG", "PAIRS must cover zero and signed-edge directed cases (>=2)")
    endfunction

    function void make_case(int scenario);
        int a, w;
        foreach (scales[c]) begin
            case (c % 5)
                0: scales[c] = -64;
                1: scales[c] = 63;
                2: scales[c] = 0;
                3: scales[c] = -3;
                default: scales[c] = 7'($urandom_range(127)-64);
            endcase
        end
        lengths[0] = K_MAX;
        lengths[1] = (scenario < 2) ? (K_MAX+1)/2 : $urandom_range(K_MAX, 1);
        lengths[2] = 1;
        for (int tile = 0; tile < TILES; tile++) begin
            for (int k = 0; k < lengths[tile]; k++) begin
                for (int p = 0; p < P; p++) begin
                    case (scenario)
                        0: a = 0;
                        1: begin
                            case ((k+p+tile) % 5)
                                0: a = -128;
                                1: a = 127;
                                2: a = -1;
                                3: a = -4;
                                default: a = 0;
                            endcase
                        end
                        default: a = ((k % 4) == 0) ? 0 : int'($urandom_range(255))-128;
                    endcase
                    a_words[tile][k][8*p+:8] = a[7:0];
                end
                for (int c = 0; c < C; c++) begin
                    if (scenario == 1)
                        w = ((k+c+tile) % 2 == 0) ? -8 : 7;
                    else
                        w = int'($urandom_range(15))-8;
                    w_words[tile][k][4*c+:4] = w[3:0];
                end
            end
        end
    endfunction

    task write_scales();
        foreach (scales[c]) begin
            vif.cfg_we = 1;
            vif.cfg_col = COL_W'(c);
            vif.cfg_exp = scales[c];
            @(negedge vif.clk);
        end
        vif.cfg_we = 0;
    endtask

    task load_tile(int tile);
        // The two pins carry independent addresses, order, and write strobes.
        fork
            begin
                for (int k = 0; k < lengths[tile]; k++) begin
                    vif.act_we = 1;
                    vif.act_bank = tile[0];
                    vif.act_addr = K_AW'(k);
                    vif.act_data = a_words[tile][k];
                    @(negedge vif.clk);
                end
                vif.act_we = 0;
            end
            begin
                for (int k = lengths[tile]-1; k >= 0; k--) begin
                    vif.weight_we = 1;
                    vif.weight_bank = tile[0];
                    vif.weight_addr = K_AW'(k);
                    vif.weight_data = w_words[tile][k];
                    @(negedge vif.clk);
                    vif.weight_we = 0;
                    if (k % 3 == 1) @(negedge vif.clk);
                end
            end
        join
    endtask

    task compute_tile(int tile, bit sparse, bit [1:0] plane);
        while (vif.cmd_ready !== 1'b1) @(negedge vif.clk);
        vif.compute_bank = tile[0];
        vif.first_tile = tile == 0;
        vif.k_last = K_AW'(lengths[tile]-1);
        vif.skip_enable = sparse;
        vif.digit_plane = plane;
        vif.compute = 1;
        @(negedge vif.clk);
        vif.compute = 0;
        // Deliberately vary all compute fields after acceptance.
        vif.compute_bank = !tile[0];
        vif.first_tile = tile != 0;
        vif.k_last = '0;
        vif.skip_enable = !sparse;
        vif.digit_plane = ~plane;
    endtask

    task run_reduction(bit sparse, bit [1:0] plane);
        fork
            write_scales();
            load_tile(0);
        join
        for (int t = 0; t < TILES; t++) begin
            compute_tile(t, sparse, plane);
            fork
                begin
                    if (t+1 < TILES) load_tile(t+1);
                end
                begin
                    while (vif.compute_done !== 1'b1) @(negedge vif.clk);
                end
            join
        end
        while (vif.cmd_ready !== 1'b1) @(negedge vif.clk);
        vif.drain = 1;
        vif.out_ready = 0;
        @(negedge vif.clk);
        vif.drain = 0;
        while (vif.out_valid !== 1'b1) @(negedge vif.clk);
        repeat (3) @(negedge vif.clk);
        while (vif.drain_done !== 1'b1) begin
            vif.out_ready = $urandom_range(3) != 0;
            @(negedge vif.clk);
        end
        vif.out_ready = 0;
        // Allow the passive monitor to sample the completion pulse.
        @(negedge vif.clk);
    endtask

    task reset_core();
        vif.rst = 1;
        repeat (2) @(negedge vif.clk);
        vif.rst = 0;
        // Observe the pipe emptying horizon after cancellation.
        repeat (10) begin
            @(negedge vif.clk);
            if (vif.cmd_ready !== 1'b1 || vif.issue_valid !== 1'b0 ||
                vif.out_valid !== 1'b0 || vif.compute_done !== 1'b0 || vif.drain_done !== 1'b0)
                `uvm_fatal("RESET", "Stale compute or drain event after reset")
        end
    endtask

    task exercise_reset();
        make_case(1);
        load_tile(0);
        compute_tile(0, 0, 2'd2);
        while (vif.issue_valid !== 1'b1) @(negedge vif.clk);
        @(negedge vif.clk);
        reset_core();  // A launched PE product is still in flight.

        fork
            write_scales();
            load_tile(0);
        join
        compute_tile(0, 0, 2'd3);
        while (vif.compute_done !== 1'b1) @(negedge vif.clk);
        while (vif.cmd_ready !== 1'b1) @(negedge vif.clk);
        vif.drain = 1;
        vif.out_ready = 0;
        @(negedge vif.clk);
        vif.drain = 0;
        while (vif.out_valid !== 1'b1) @(negedge vif.clk);
        repeat (20) @(negedge vif.clk);
        reset_core();  // Cancel reserved output entries under sustained backpressure.
    endtask

    // Recombine raw sparse outputs and compare with direct INT8 x INT4 GEMM.
    task compare_planes(int scenario);
        int signed combined[P][C];
        int signed a, w, golden;
        int before_cycles, dense_cycles, sparse_cycles;
        foreach (combined[p,c]) combined[p][c] = 0;
        for (int plane = 0; plane < 4; plane++) begin
            before_cycles = scoreboard.tile_cycles;
            run_reduction(0, 2'(plane));
            dense_cycles = scoreboard.tile_cycles - before_cycles;
            before_cycles = scoreboard.tile_cycles;
            run_reduction(1, 2'(plane));
            sparse_cycles = scoreboard.tile_cycles - before_cycles;
            if (scenario == 0 && sparse_cycles >= dense_cycles)
                `uvm_error("SKIP", "All-zero tile missed a compute cycle reduction")
            `uvm_info("PAIR", $sformatf("case=%0d plane=%0d dense_compute_cycles=%0d sparse_compute_cycles=%0d",
                                        scenario, plane, dense_cycles, sparse_cycles), UVM_LOW)
            foreach (combined[p,c])
                combined[p][c] += scoreboard.last_result[p][c] * (1 << (2*plane));
        end
        foreach (combined[p,c]) begin
            golden = 0;
            for (int tile = 0; tile < TILES; tile++)
                for (int k = 0; k < lengths[tile]; k++) begin
                    a = int'($signed(a_words[tile][k][8*p+:8]));
                    w = int'($signed(w_words[tile][k][4*c+:4]));
                    golden += a*w;
                end
            if (combined[p][c] !== golden)
                `uvm_fatal("RECONSTRUCT", $sformatf("case=%0d (%0d,%0d) sum=%0d expected=%0d",
                                                   scenario, p, c, combined[p][c], golden))
        end
    endtask

    task run_phase(uvm_phase phase);
        phase.raise_objection(this);
        fork : bounded_run
            begin
                repeat (4*pairs) repeat (100*(TILES*K_MAX + P*C + C + 64))
                    @(posedge vif.clk);
                `uvm_fatal("TIMEOUT", "Run exceeded cycle budget")
            end
            begin
                repeat (3) @(negedge vif.clk);
                vif.rst = 0;
                exercise_reset();
                for (int pair = 0; pair < pairs; pair++) begin
                    make_case(pair);
                    compare_planes(pair);
                end
            end
        join_any
        disable bounded_run;
        if (scoreboard.drains != 8*pairs || scoreboard.words != 8*pairs*P*C ||
            scoreboard.stalls == 0 || scoreboard.overlaps == 0)
            `uvm_error("COVERAGE", $sformatf("drains=%0d words=%0d stalls=%0d overlaps=%0d",
                       scoreboard.drains, scoreboard.words, scoreboard.stalls, scoreboard.overlaps))
        phase.drop_objection(this);
    endtask

    function void report_phase(uvm_phase phase);
        uvm_report_server server;
        super.report_phase(phase);
        server = uvm_report_server::get_server();
        if (server.get_severity_count(UVM_ERROR) == 0 && server.get_severity_count(UVM_FATAL) == 0)
            `uvm_info("MATRIX_UVM_PASS", $sformatf("cases=%0d planes_per_case=4 outputs=%0d stalls=%0d overlapped_write_cycles=%0d",
                      pairs, scoreboard.words, scoreboard.stalls, scoreboard.overlaps), UVM_NONE)
    endfunction
endclass
