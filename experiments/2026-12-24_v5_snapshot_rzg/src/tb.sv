`timescale 1ns/1ps
`default_nettype none

module tb_v5_sweep;
    localparam integer P = 10, C = 256, LANES = 64, GROUPS = 4, BEATS = P * GROUPS;
    // 0.5 GB/s at 200 MHz adds exactly five half-bytes per cycle.
    // Charge each accepted transfer in those same units.
    localparam integer IA_BITS = 8 * P, IA_COST = 2 * 16 * P, W_COST = C;

    integer k = 1024, ia_windows;
    integer rate2 = 32, service, reuse_tiles = 1;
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

    reg [2:0] m_slot=0;
    v4_gemm_core #(
        .P(P), .C(C), .K_MAX(1024),
        .ROW_DRAIN_LANES(LANES), .SM_LANES(16),
        .RESIDENT_TILES(2), .IA_WINDOW_WRITE(1), .COL_TILES(4)
    ) core (
        .clk(clk), .rst(rst),
        .act_we(act_we), .act_bank(tile_bank), .act_addr(ia_write_k), .act_data(act_data),
        .weight_we(weight_write), .weight_bank(weight_tile_bank), .weight_addr(tile_addr), .weight_data(weight_data),
        .compute(compute), .compute_bank(compute_bank), .digit_plane(digit_plane),
        .k_last(10'(k - 1)), .skip_enable(skip_enable),
        .drain_m(m_slot), .score_addr(8'd0), .score_valid(1'b0), .score_data(512'd0), .drain(drain), .drain_plane(drain_plane), .drain_first_accum(drain_first_accum),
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

    integer output_end=0;
    integer cycle = 0, first_edge = 0, issues = 0, ia_loaded = 0, w_loaded = 0, released = 0;
    integer completed_planes = 0, drained = 0, ia_writes = 0, writes = 0;
    integer bypass_beats = 0, sm_beats = 0, sm_runs = 0, sm_cycles_total = 0;
    integer result_fd;
    string path;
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
        if (!rst && bypass_valid) begin
            bypass_beats++;
            if (bypass_beats==expected_bypass_beats) output_end=cycle;
        end
        if (!rst && sm_out_valid) sm_beats++;
    end


    // One unit is one 10-row tile, or four QK columns for the same rows.
    integer units, slabs, warm, resident_words, excluded=0;
    reg [1279:0] ia[0:2559];
    reg [1023:0] weights[0:16383], successor[0:1023];
    integer hit=0, hint=0, first_bank=0, hint_begin=0, hint_end=0;
    integer chain_fd, seq=0, last_edge=0, accepted, ix;
    string op, next_op, expected_op, root_path;
    // A full 128 KiB weight bank is the handoff unit. No data is
    // deposited directly into the DUT between commands.
    wire [0:0] active_b = compute_bank[23];
    function automatic integer a_base(input integer t);
        if (!warm) a_base=(t%2)*1024;
        else if (slabs==40 && !run_softmax) a_base=640;
        else a_base=((t%slabs)*k_chunks + (t/slabs)%k_chunks)*ia_windows;
    endfunction
    task automatic preload(input integer pos, input integer length, input integer addr);
        integer i;
        for(i=0;i<length;i++) begin
            act_we=1;
            {tile_bank,ia_write_k}=15'((addr+i)*16);
            act_data=ia[pos+i];
            @(negedge clk);
        end
        act_we=0;
    endtask
    task automatic fill_banks;
        integer ia_tile, ia_win, w_group, w_row, credit, w_groups, ia_total, w_rows_per_grp;

        reg want_ia, want_w, ia_urgent;
        ia_tile = 0; ia_win = 0; w_group = hit; w_row = 0;
        ia_total       = warm ? 0 : units;
        w_groups       = units / reuse_tiles + hint;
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
                             (ia_win * 16 <= w_row || credit >= IA_COST + W_COST)));
                if (want_ia && credit >= IA_COST &&
                    (ia_urgent || credit >= IA_COST + W_COST)) begin
                    tile_bank = ia_tile % 2;
                    ia_write_k = ia_win * 16;
                    act_data=ia[((ia_tile%slabs)*k_chunks+(ia_tile/slabs)%k_chunks)*ia_windows+ia_win];
                    act_we = 1;
                    ia_win++;
                    if (ia_win == ia_windows) begin
                        ia_win = 0;
                        ia_tile++;
                    end
                    credit -= IA_COST;
                end
                if (want_w && credit >= W_COST && (!ia_urgent || act_we)) begin
                    weight_tile_bank = (first_bank+w_group) % 2;
                    if (w_group == units/reuse_tiles) begin
                        if (!hint || released < units-reuse_tiles) $fatal(1,"early prefetch");
                        if (w_row==0) hint_begin=cycle+1;
                        if (w_row==1023) hint_end=cycle+1;
                        weight_data=successor[w_row];
                    end else weight_data=weights[(w_group*reuse_tiles/slabs)*w_rows_per_grp+w_row];
                    tile_addr = 12'(w_row);
                    weight_write = 1;
                    w_row++;
                    if (w_row == w_rows_per_grp) begin
                        w_row = 0;
                        w_group++;
                    end
                    credit -= W_COST;
                end
                want_ia = (ia_tile < ia_total) && (ia_tile < released + 2);
                credit = credit % ((ia_tile < ia_total && (want_ia || w_group == w_groups)) ? IA_COST : W_COST);
                @(negedge clk);
                act_we = 0;
                weight_write = 0;
            end
        end
    endtask

    task automatic run_core;
        integer t,g,col,kc,addr;
        for(t=0;t<units;t++) begin
            if(warm && slabs==40 && !run_softmax && t>0) begin
                // PV has only one rolling slab. Keep refill out of timing.
                while (bypass_beats<t*BEATS) @(negedge clk);
                preload(t*ia_windows,ia_windows,640);
                excluded+=ia_windows;
            end
            while ((!warm && ia_loaded<=t) || w_loaded<=t/reuse_tiles) @(negedge clk);
            kc=(t/slabs)%k_chunks;
            addr=a_base(t);
            m_slot=slabs==40 ? 0 : t%slabs;
            for(col=0;col<(run_softmax?4:1);col++) begin
                for(g=0;g<4;g++) begin
                    compute_bank={1'((first_bank+t/reuse_tiles)%2),addr[10],12'(col*k),addr[9:0]};
                    compute=1; digit_plane=g;
                    @(posedge clk); while(!cmd_ready) @(posedge clk);
                    @(negedge clk); compute=0;
                    drain=1; drain_plane=g; drain_first_accum=kc==0 && g==0;
                    drain_final_plane=kc==k_chunks-1 && g==3;
                    drain_col_tile=col; drain_softmax_en=run_softmax;
                    @(posedge clk); while(!cmd_ready) @(posedge clk);
                    @(negedge clk); drain=0;
                end
            end
            if(run_softmax) begin
                while(drained<16*(t+1)) @(negedge clk);
                repeat(7) @(negedge clk);
                while(sm_busy) @(negedge clk);
                softmax_start=1;
                @(negedge clk); softmax_start=0;
            end
        end
    endtask
    always @(posedge clk) if(!rst) begin
        if(weight_write && hint_begin && weight_tile_bank==active_b && computing) $fatal(1,"live bank overwritten");
        if(cycle>20000000) $fatal(1,"timeout");
        if(bypass_valid) $fdisplay(result_fd,"%d %d %h",bypass_row,bypass_group,bypass_int8_vec);
        if(sm_out_valid) $fdisplay(result_fd,"%d %d %d %d %h %h",sm_out_row,sm_out_col_tile,sm_out_group,sm_out_sub,sm_out_mask,sm_out_int8_vec);
    end
    reg [1023:0] previous_hint[0:1023];
    task automatic run_op;
        integer groups, start_cycle, finish_cycle;
        groups=units/(warm?slabs:1);
        if (seq && op!=expected_op) $fatal(1,"nonadjacent successor");
        if (hint) $readmemh({root_path,"/",next_op,"/w.hex"},successor,0,1023);
        issues=0; ia_loaded=0; w_loaded=hit; released=0; writes=0; ia_writes=0;
        completed_planes=0; drained=0; bypass_beats=0; sm_beats=0; sm_runs=0;
        hint_begin=0; hint_end=0; output_end=0; excluded=0;
        qk_resident_4col=run_softmax;
        reuse_tiles=warm ? slabs : 1;
        tiles=units*(run_softmax?4:1);
        ia_windows=k/16;
        resident_words=slabs*k_chunks*ia_windows;
        $readmemh({path,"/ia.hex"},ia,0,resident_words-1);
        $readmemh({path,"/w.hex"},weights,0,tiles*k/slabs-1);
        if(hit) for(ix=0;ix<1024;ix++)
            if(weights[ix]!==previous_hint[ix]) $fatal(1,"wrong successor weight");
        if(hint) for(ix=0;ix<1024;ix++) previous_hint[ix]=successor[ix];
        if(warm && !hit) begin
            if(slabs==40 && !run_softmax) preload(0,ia_windows,640);
            else preload(0,resident_words,0);
        end
        expected_sm_runs=run_softmax?units:0;
        expected_sm_beats=expected_sm_runs*640;
        expected_bypass_beats=run_softmax?0:units/k_chunks*BEATS;
        start_cycle=cycle+1;
        if(hit && start_cycle!=last_edge+1) $fatal(1,"gap");
        fork fill_banks(); run_core(); join
        while(drained<4*tiles || sm_runs<expected_sm_runs || sm_beats<expected_sm_beats ||
              bypass_beats<expected_bypass_beats) @(negedge clk);
        finish_cycle=cycle;
        if(hint && (hint_begin==0 || hint_end<hint_begin || hint_end>finish_cycle)) $fatal(1,"incomplete handoff");
        if(issues!=target_issues || writes!=(groups+hint-hit)*1024 || sm_beats!=expected_sm_beats ||
           bypass_beats!=expected_bypass_beats || (!warm && ia_writes!=units*ia_windows))
            $fatal(1,"issues=%0d expected=%0d W=%0d IA=%0d",issues,target_issues,writes,ia_writes);
        $fclose(result_fd);
        $display("HANDOFF %s %0d %0d %0d %0d %0d %0d %0d %0d",op,first_bank,hit,hint,start_cycle,hint_begin,hint_end,output_end,finish_cycle);
        $display("V5_PASS %0d %0d %0d %0d %0d",finish_cycle-start_cycle+1-excluded,issues,writes*128,
                 warm?0:ia_writes*160,sm_runs);
        first_bank=(first_bank+groups)%2;
        expected_op=next_op; hit=hint; last_edge=finish_cycle; seq++;
    endtask
    initial begin
        if(!$value$plusargs("path=%s",root_path) || !$value$plusargs("skip=%d",mode) ||
           !$value$plusargs("warm=%d",warm) || !$value$plusargs("rate2=%d",rate2)) $fatal;
        if(rate2<1 || rate2>64) $fatal(1,"invalid bandwidth");
        service=5*rate2;
        $display("BANDWIDTH half_bytes_per_cycle=%0d",service);
        skip_enable=mode;
        repeat(24) @(negedge clk);
        rst=0;
        if($test$plusargs("chain")) begin
            chain_fd=$fopen("chain.txt","r");
            while($fscanf(chain_fd,"%s %d %d %s",op,units,target_issues,next_op)==4) begin
                k=1024; slabs=5; k_chunks=1; run_softmax=0;
                hint=(next_op!="-");
                path={root_path,"/",op};
                result_fd=$fopen({op,".txt"},"w");
                run_op();
            end
            if(hit || seq<2) $fatal(1,"bad chain");
            $display("CHAIN_PASS %0d",seq);
        end else begin
            if(!$value$plusargs("units=%d",units) || !$value$plusargs("k=%d",k) ||
               !$value$plusargs("slabs=%d",slabs) || !$value$plusargs("chunks=%d",k_chunks) ||
               !$value$plusargs("soft=%d",run_softmax) || !$value$plusargs("issues=%d",target_issues)) $fatal;
            path=root_path; op="single";
            result_fd=$fopen("output.txt","w");
            run_op();
        end
        $finish;
    end
endmodule
`default_nettype wire
