`timescale 1ns/1ps
`default_nettype none
module tb_v4_gemm_core;
    reg clk = 0, rst = 1;
    always #2.5 clk = ~clk;
    initial #500000 $fatal(1, "V4 watchdog");

    reg act_we = 0, act_bank = 0, weight_we = 0, weight_bank = 0;
    reg [13:0] act_addr = 0;
    reg [11:0] weight_addr = 0;
    reg [1279:0] act_data = 0;
    reg [1023:0] weight_data = 0;
    reg compute = 0, drain = 0, skip_enable = 1;
    reg [23:0] compute_bank = 0;
    reg [1:0] digit_plane = 0, drain_plane = 0, drain_col_tile = 0;
    reg [9:0] k_last = 0;
    reg drain_first_accum = 0, drain_final_plane = 0, drain_softmax_en = 0;
    reg [4:0] drain_pot_shift = 0;
    reg softmax_start = 0;
    wire [10:0] cfg_softmax_len = 11'd1018;
    wire cmd_ready, compute_done, drain_done, accum_done, issue_valid;
    wire bypass_valid, bypass_last, sm_out_valid, sm_out_last, sm_done;
    reg bypass_ready = 1, sm_out_ready = 1;
    wire [3:0] bypass_row, sm_out_row;
    wire [1:0] bypass_group, bypass_col_tile, sm_out_group, sm_out_col_tile, sm_out_sub;
    wire [511:0] bypass_int8_vec;
    wire [127:0] sm_out_int8_vec;
    wire [15:0] sm_out_mask;
`ifdef V4_TEST_ACC16
    localparam integer PLANE_W = 16;
    v4_gemm_core #(.PLANE_W(PLANE_W)) dut (.*);
`else
    localparam integer PLANE_W = 12;
    v4_gemm_core dut (.*);
`endif
    localparam logic [PLANE_W-1:0] PEAK = PLANE_W == 12 ? 0 : 24576;
    initial begin
        if ($bits(dut.drain_out_plane_vec) != 64*PLANE_W ||
            $bits(dut.drain_sums) != 64*PLANE_W)
            $fatal(1, "Wrong drain width");
    end

    function automatic signed [PLANE_W-1:0] boundary_sum(input [3:0] row);
        case (row)
            0: boundary_sum = 2047;
            1: boundary_sum = -2048;
            2: boundary_sum = PLANE_W == 12 ? -2048 : 2048;
            3: boundary_sum = PLANE_W == 12 ? 2047 : -2049;
            default: boundary_sum = 0;
        endcase
    endfunction

    reg [1279:0] ia1 [0:3], ia2 [0:1];
    reg [1023:0] w1 [0:63], w2 [0:127];
    reg [7:0] gold1 [0:2559], gold2 [0:10239];
    integer reads = 0, skipped = 0, beats = 0, sm_beats = 0, cycles = 0;
    integer n_issue = 0, n_retire = 0, overlap = 0, last_stalls = 0;
    reg [3:0] issue_history = 0, pages = 0;
    reg [1535:0] held_psum;
    reg check_hold = 0, check_peak = 0, check_boundary = 0;
    wire accept = dut.drain_out_valid && dut.drain_out_ready;
    wire rd_en = dut.u_psum_accum_requant.psum_rd_en;
    wire [3:0] page_en = dut.u_frontend.g_w_pipeline.g_weight_group[0].u_weight_ram.page_rd_en;

    always @(posedge clk) if (!rst) begin
        cycles <= cycles + 1;
        if (dut.u_pe_array.retire !== issue_history[3])
            $fatal(1, "Wrong E5 retire at cycle %0d", cycles);
        issue_history <= {issue_history[2:0],issue_valid};
        if (issue_valid) n_issue <= n_issue + 1;
        if (dut.u_pe_array.retire) n_retire <= n_retire + 1;
        if (issue_valid && accept) overlap <= overlap + 1;
        if (compute_done && n_issue != n_retire) $fatal(1, "Premature compute_done");
        // A one-product tail error could disappear after rounding by 2^8.
        if (check_peak && accept && dut.drain_out_plane_vec !==
            (dut.d_plane_q == 0 ? {64{PEAK}} : '0))
            $fatal(1, "Incorrect full-K partial sum on plane %0d", dut.d_plane_q);
        if (check_boundary && accept && dut.drain_out_plane_vec !==
            (dut.d_plane_q == 0 ? {64{boundary_sum(dut.drain_out_row)}} : '0))
            $fatal(1, "Boundary mismatch row=%0d plane=%0d got=%0d",
                   dut.drain_out_row, dut.d_plane_q, $signed(dut.drain_out_plane_vec[0 +: PLANE_W]));
        if (rd_en !== (accept && !dut.d_first_q)) $fatal(1, "Psum read gate");
        if (rd_en) reads <= reads + 1;
        if (accept && dut.d_first_q) skipped <= skipped + 1;
        if (check_hold && dut.u_psum_accum_requant.rd_psum_q !== held_psum)
            $fatal(1, "Psum output changed with read disabled");
        held_psum <= dut.u_psum_accum_requant.rd_psum_q;
        check_hold <= !rd_en;
        pages <= pages | page_en;
    end

    // Force stalls before the last Softmax beat can be accepted.
    always @(negedge clk) if (!rst) begin
        bypass_ready = cycles % 5 != 0;
        if (!sm_out_valid || !sm_out_last) last_stalls = 0;
        sm_out_ready = cycles % 7 != 0;
        if (sm_out_valid && sm_out_last && last_stalls < 5) begin
            sm_out_ready = 0;
            last_stalls = last_stalls + 1;
        end
    end

    reg [7:0] expected [0:2559];
    always @(posedge clk) begin : scoreboard
        integer j, col;
        if (!rst && bypass_valid && bypass_ready) begin
            if (bypass_row !== 9 - (beats % 10) || bypass_group !== (beats % 40)/10 ||
                bypass_last !== (beats % 40 == 39)) $fatal(1, "Bypass tag %0d", beats);
            for (j=0; j<64; j=j+1) begin
                col = j*4 + bypass_group;
                if (bypass_int8_vec[j*8 +: 8] !== expected[bypass_row*256+col])
                    $fatal(1, "Bypass beat %0d col %0d got %0d expected %0d", beats, col,
                           bypass_int8_vec[j*8 +: 8], expected[bypass_row*256+col]);
            end
            beats <= beats + 1;
        end
        if (!rst && sm_out_valid && sm_out_ready) begin
            if ({sm_out_row,sm_out_col_tile,sm_out_group,sm_out_sub} !== 10'(sm_beats % 640) ||
                sm_out_last !== (sm_beats % 640 == 639)) $fatal(1, "Softmax tag %0d",sm_beats);
            for (j=0; j<16; j=j+1) begin
                col = sm_out_col_tile*256 + (sm_out_sub*16+j)*4 + sm_out_group;
                if (sm_out_mask[j] !== (col < 1018)) $fatal(1, "Softmax mask");
                if (col < 1018 && sm_out_int8_vec[j*8 +: 8] !== gold2[sm_out_row*1024+col])
                    $fatal(1, "Softmax beat %0d col %0d", sm_beats, col);
            end
            sm_beats <= sm_beats + 1;
        end
    end

    // Submit the next computation as soon as the previous drain is accepted.
    task automatic plane(input [23:0] banks, input [9:0] kl, input [1:0] pl,
                         input first, input final_p, input [4:0] sh, input sm, input [1:0] ct);
        begin
            compute_bank = banks; k_last = kl; digit_plane = pl; compute = 1;
            do @(posedge clk); while (!cmd_ready);
            @(negedge clk);
            compute = 0;
            drain_plane = pl; drain_first_accum = first; drain_final_plane = final_p;
            drain_pot_shift = sh; drain_softmax_en = sm; drain_col_tile = ct; drain = 1;
            do @(posedge clk); while (!cmd_ready);
            @(negedge clk);
            drain = 0;
        end
    endtask

    // Independent port check with page changes, collisions avoided by offset.
    reg ram_we = 0, ram_re = 0;
    reg [12:0] wa = 0, ra = 0;
    reg [127:0] wd = 0;
    wire [127:0] q;
    v4_weight_ram ram(.clk(clk), .wr_en(ram_we), .wr_row(wa), .wr_data(wd),
                      .rd_en(ram_re), .rd_row(ra), .rd_data(q));
    task automatic check_ram;
        integer x;
        begin
            ram_we = 1;
            for (x=0; x<8; x=x+1) begin
                wa = {x[1:0],{11{x[2]}}}; wd = {16{8'(x+1)}};
                @(negedge clk);
            end
            for (x=0; x<8; x=x+1) begin
                ra = {x[1:0],{11{x[2]}}}; ram_re = 1;
                wa = {~x[1:0],11'd5}; wd = {16{8'(x+20)}};
                @(negedge clk);
                if (ram.page_rd_en !== (4'b1 << ra[12:11]) ||
                    ram.page_wr_en !== (4'b1 << wa[12:11]) || q !== {16{8'(x+1)}})
                    $fatal(1,"Page read/write %0d",x);
            end
            ram_we = 0; ram_re = 0; ra = 0;
            @(negedge clk);
            if (q !== {16{8'd8}} || ram.page_rd_en !== 0 || ram.page_wr_en !== 0)
                $fatal(1,"RAM did not hold");
            ram_re = 1;
            for (x=4; x<8; x=x+1) begin
                ra = {~x[1:0],11'd5};
                @(negedge clk);
                if (q !== {16{8'(x+20)}}) $fatal(1,"Concurrent write lost");
            end
            ram_re = 0;
            $display("WEIGHT_RAM_PASS pages=4 simultaneous_rw=1 hold=1");
        end
    endtask

    integer i, kt, g, round_id, ct, off, issue_base;
    initial begin
        $readmemh("t1_ia.mem",ia1); $readmemh("t1_w.mem",w1); $readmemh("t1_gold.mem",gold1);
        $readmemh("t2_ia.mem",ia2); $readmemh("t2_w.mem",w2); $readmemh("t2_gold.mem",gold2);
        repeat(4) @(negedge clk);
        check_ram();
        rst = 0;
        // Cross page 0 -> 1 inside the first K chunk. Repeat without skip.
        for (i=0; i<2560; i=i+1) expected[i] = gold1[i];
        for (i=0; i<64; i=i+1) begin
            act_we = i<4; act_addr = i*16;
            if (act_we) act_data = ia1[i];
            weight_we = 1; weight_addr = 2032+i; weight_data = w1[i];
            @(negedge clk);
        end
        weight_we = 0;
        for (round_id=0; round_id<2; round_id=round_id+1) begin
            skip_enable = round_id == 0;
            for (kt=0; kt<2; kt=kt+1)
                for (g=0; g<4; g=g+1)
                    plane({2'b00,12'(2032+32*kt),10'(2*kt)},31,g,
                          kt==0 && g==0,kt==1 && g==3,6,0,0);
            while (beats < 40*(round_id+1)) @(negedge clk);
        end
        if (reads!=560 || skipped!=80) $fatal(1,"Cross-K read counts");
        $display("LINEAR_PASS beats=%0d psum_reads=%0d first_skipped=%0d",beats,reads,skipped);

        // Maximum positive BG0 term (-4)*(-8), then three all-zero planes.
        skip_enable = 1;
        for (i=0; i<768; i=i+1) begin
            act_we = i<48; act_addr = i*16; act_data = {160{8'hfc}};
            weight_we = 1; weight_addr = 3328+i; weight_data = {256{4'h8}};
            @(negedge clk);
        end
        weight_we = 0;
        for (i=0; i<2560; i=i+1) expected[i] = PLANE_W == 12 ? 0 : 96;
        issue_base = n_issue;
        check_peak = 1;
        for (g=0; g<4; g=g+1)
            plane({2'b00,12'd3328,10'd0},767,g,g==0,g==3,8,0,0);
        while (beats < 120) @(negedge clk);
        check_peak = 0;
        if (n_issue-issue_base != 768) $fatal(1, "Missing full-K terms");
        $display("MAX_K_CHECK width=%0d k=768 full=24576 stored=%0d int8=%0d beats=40",
                 PLANE_W, PEAK, expected[0]);

        // BG0 rows 0..3 before truncation: +2047, -2048, +2048, -2049.
        // Rows 0 and 2 reach +2048 after 64 terms. Row 0 then returns in range.
        for (i=0; i<129; i=i+1) begin
            act_we = i<9; act_addr = i*16; act_data = '0;
            for (off=0; off<16; off=off+1) begin
                if (i<4) begin
                    act_data[off*80    +: 8] = 8'hfc;
                    act_data[off*80+16 +: 8] = 8'hfc;
                end
                if (i<8) begin
                    act_data[off*80+8  +: 8] = 8'h02;
                    act_data[off*80+24 +: 8] = 8'h02;
                end
            end
            if (i==8) begin
                act_data[0  +: 8] = 1;
                act_data[24 +: 8] = 1;
            end
            weight_we = 1; weight_addr = i;
            weight_data = i==128 ? {256{4'hf}} : {256{4'h8}};
            @(negedge clk);
        end
        weight_we = 0;
        for (i=0; i<2560; i=i+1)
            case (i/256)
                0: expected[i] = 64;
                1: expected[i] = -64;
                2: expected[i] = PLANE_W == 12 ? -64 : 64;
                3: expected[i] = PLANE_W == 12 ? 64 : -64;
                default: expected[i] = 0;
            endcase
        check_boundary = 1;
        for (g=0; g<4; g=g+1)
            plane(24'd0,128,g,g==0,g==3,5,0,0);
        while (beats < 160) @(negedge clk);
        check_boundary = 0;
        $display("BOUNDARY_PASS width=%0d full=2047,-2048,2048,-2049 stored=%0d,%0d,%0d,%0d",
                 PLANE_W, boundary_sum(0),boundary_sum(1),boundary_sum(2),boundary_sum(3));

        // Cross pages 2 -> 3 and run QK on output banks 0,1,0.
        weight_bank = 1; act_bank = 1;
        for (i=0; i<128; i=i+1) begin
            act_we = i<2; act_addr = i*16;
            if (act_we) act_data = ia2[i];
            weight_we = 1; weight_addr = 2032+i; weight_data = w2[i];
            @(negedge clk);
        end
        weight_we = 0;
        for (round_id=0; round_id<3; round_id=round_id+1) begin
            for (ct=0; ct<4; ct=ct+1)
                for (g=0; g<4; g=g+1)
                    plane({2'b11,12'(2032+32*ct),10'd0},31,g,g==0,g==3,5,1,ct);
            while (!drain_done) @(negedge clk);
            repeat(5) @(negedge clk);
            softmax_start = 1;
            @(negedge clk); softmax_start = 0;
            while (!sm_done) @(negedge clk);
            if (sm_beats != (round_id+1)*640) $fatal(1,"Softmax beat count");
        end
        if (reads!=2240 || skipped!=640 || pages!==4'hf || beats!=160 || n_issue!=n_retire)
            $fatal(1,"Counts reads=%0d skipped=%0d pages=%h",reads,skipped,pages);
`ifdef V2_ACC_SNAPSHOT
        if (overlap==0) $fatal(1,"Missing overlap");
`else
        if (overlap!=0) $fatal(1,"Unexpected overlap");
`endif
        $display("V4_SIM_PASS bypass=%0d softmax=%0d pages=%b issues=%0d retire=%0d overlap=%0d psum_reads=%0d first_skipped=%0d",
                 beats,sm_beats,pages,n_issue,n_retire,overlap,reads,skipped);
        $finish;
    end
endmodule
`default_nettype wire
