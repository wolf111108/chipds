// Stream paired operand rows into the same core ports as the Phase P replay.
`timescale 1ns/1ps
module tb_bw;
    // Historical gate replays define only BW_K and SOFT_LANES.
`ifdef BW_P
    localparam integer P=`BW_P, C=`BW_C;
`else
    localparam integer P=8, C=256;
`endif
    localparam integer LANES=`SOFT_LANES, GROUPS=C/LANES, BEATS=P*GROUPS;
    localparam integer ROW_W=$clog2(P), COL_W=$clog2(C);
    localparam integer IA_BITS=8*P, IA_WINDOW_BYTES=16*P, W_BYTES=C/2;
    localparam integer ROW_BYTES=P+W_BYTES;
    parameter K=`BW_K; // Also used by the registered 8x256 gate fixture.
    integer k=K, ia_windows;
    integer gbps, service, reuse_tiles=1;
    reg first_ready_logged=0;
    reg clk=0, rst=1;
    always #2.5 clk=~clk;
    reg cfg_we=0, compute=0, drain=0;
    reg [23:0] compute_bank=0;
    reg first_tile=0, skip_enable=0;
    reg [1:0] digit_plane=0;
    reg [COL_W-1:0] cfg_col=0;
    wire cmd_ready,compute_done,drain_done,issue_valid,out_valid,out_last;
    wire [ROW_W-1:0] out_row;
    wire [COL_W-1:0] out_col;
    wire [LANES-1:0] out_lane_mask;
    wire [32*LANES-1:0] out_acc_vec,out_fp32_vec;
    reg act_we=0, tile_bank=0;
    reg [9:0] tile_addr=0;
    `ifdef BW_IA_WINDOW
    localparam IA_WINDOW = 1;
    reg weight_write=0, weight_tile_bank=0;
    reg [13:0] ia_write_k=0;
    reg [16*IA_BITS-1:0] act_data=0;
    `else
    localparam IA_WINDOW = 0;
    wire weight_write = act_we;
    wire weight_tile_bank = tile_bank;
    wire [9:0] ia_write_k = tile_addr;
    reg [IA_BITS-1:0] act_data=0;
    `endif
    reg [4*C-1:0] weight_data=0;
`ifdef V2_ACC_SNAPSHOT
    reg sink_ready=1;
    integer stall_remaining=0, stall_requested=0;
    always @(negedge clk) begin
        if (out_valid && stall_remaining>0) begin
            sink_ready=0;
            stall_remaining--;
        end else sink_ready=1;
    end
`else
    wire sink_ready=1'b1;
`endif
`ifdef BW_REGISTERED_FIXTURE
    `include "fixture.svh"
`else
    v2_gemm_core
`ifndef BW_NETLIST
        #(.P(P),.C(C),.K_MAX(768),.ROW_DRAIN_LANES(LANES),.RESIDENT_TILES(2),.IA_WINDOW_WRITE(IA_WINDOW))
`endif
        core(.weight_we(weight_write),.weight_bank(weight_tile_bank),.act_bank(tile_bank),.weight_addr(12'(tile_addr)),
        .act_addr(14'(ia_write_k)),.k_last(10'(k-1)),.cfg_exp(7'd0),.weight_code(digit_plane),
        .out_ready(sink_ready),.out_acc(),.out_fp32(),.*);
`endif

    bit trace_pv_windows;
    initial trace_pv_windows = $test$plusargs("pv_windows");
    integer cycle=0, issues=0, beats=0, tiles, first_edge=0, ia_loaded=0, w_loaded=0, released=0;
    integer act_fd, weight_fd, golden, result, mode, target_issues;
    integer completed_planes=0, drained=0;
    integer compute_cycles=0, drain_cycles=0, load_only=0, control=0;
    integer load_compute=0, load_drain=0, load_service_cycles=0;
    integer ia_writes=0, writes=0, active_a_bank=0, active_w_bank=0;
    reg computing=0, draining=0, serving=0;
    reg [32*LANES-1:0] acc_ref,fp_ref;
    integer issues_while_draining=0, beats_while_computing=0;
    integer compute_drain=0, load_both=0, blocked_snapshot=0, stalled=0;
`ifdef V2_ACC_SNAPSHOT
    // Check valid, metadata and both vectors on every edge following a stalled beat.
    localparam PAYLOAD_BITS=ROW_W+COL_W+1+LANES+64*LANES;
    wire [PAYLOAD_BITS-1:0] payload={out_row,out_col,out_last,out_lane_mask,out_acc_vec,out_fp32_vec};
    reg [PAYLOAD_BITS-1:0] held_payload;
    reg held=0;
    always @(posedge clk) begin
        if (held && (out_valid !== 1'b1 || payload !== held_payload))
            $fatal(1,"output changed under backpressure");
        held=out_valid && !sink_ready;
        if (held) held_payload=payload;
    end
`endif

    always @(posedge clk) begin
        cycle=cycle+1;
        if (compute_done) begin
            computing=0;
            completed_planes++;
            if (completed_planes%4 == 0) released++;
        end
        if (drain_done) begin
            draining=0;
            drained++;
        end
        if (compute && cmd_ready) begin
            computing=1;
            active_w_bank=compute_bank[23];
            active_a_bank=compute_bank[22];
        end
        if (drain && cmd_ready) draining=1;
        if (computing && ((act_we && tile_bank==active_a_bank) ||
                          (weight_write && weight_tile_bank==active_w_bank)))
            $fatal(1,"active bank write");
        if (act_we) begin
            if (IA_WINDOW && ia_write_k%16 != 0) $fatal(1,"unaligned IA window");
            ia_writes++;
            if (ia_writes%(IA_WINDOW ? ia_windows : k) == 0) ia_loaded++;
        end
        if (weight_write) begin
            writes++;
            if (writes%k == 0) w_loaded++;
        end
        if (first_edge>0 && cycle>=first_edge && (drained<tiles*4 || drain_done)) begin
`ifndef V2_ACC_SNAPSHOT
            if (computing && draining) $fatal(1,"overlapping core commands");
`endif
            if (computing) compute_cycles++;
            if (draining) drain_cycles++;
            if (computing && draining) compute_drain++;
            if (issue_valid && draining) issues_while_draining++;
            if (out_valid && sink_ready && computing) beats_while_computing++;
            if (!computing && !draining) begin
                if (serving) load_only++;
                else control++;
            end
            if (serving && computing && draining) load_both++;
            if (draining && !computing && drain && !cmd_ready && completed_planes>drained+1)
                blocked_snapshot++;
            if (out_valid && !sink_ready) stalled++;
            if (serving) begin
                load_service_cycles++;
                if (computing) load_compute++;
                if (draining) load_drain++;
            end
        end
        if (tiles==2 && (cycle%512==0 || drain_done))
            $display("REPLAY cycle=%0d loaded=%0d computed=%0d drained=%0d issues=%0d beats=%0d",
                     cycle,ia_loaded,completed_planes,drained,issues,beats);
        if (issue_valid) issues=issues+1;
        if (out_valid && sink_ready) begin
            if (out_lane_mask !== {LANES{1'b1}} || out_last !== (beats%BEATS==BEATS-1))
                $fatal(1,"bad vector metadata");
            if ($fscanf(golden,"%h %h",acc_ref,fp_ref)!=2 ||
                out_row!==ROW_W'(P-1-beats%P) || out_col!==COL_W'((beats%BEATS)/P) ||
                acc_ref!==out_acc_vec || fp_ref!==out_fp32_vec)
                $fatal(1,"mismatch tile=%0d plane=%0d beat=%0d",beats/(4*BEATS),(beats/BEATS)%4,beats%BEATS);
            beats++;
        end
        // Observe after the scoreboard and cycle counters update on this edge.
        if (trace_pv_windows && first_edge>0 &&
            ((!first_ready_logged && ia_loaded>=1 && w_loaded>=1) || (drain_done && drained%4==0)))
            $display("PV_POINT %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                     drained/4, cycle, issues, beats, compute_cycles, drain_cycles, compute_drain,
                     load_only, control, ia_writes, writes, load_service_cycles, drained);
        if (first_edge>0 && ia_loaded>=1 && w_loaded>=1) first_ready_logged=1;
    end
    initial begin
        wait(first_edge>0);
        repeat(tiles*(k*100+500)+1000) @(negedge clk);
        $fatal(1,"sweep watchdog");
    end
    `ifdef BW_IA_WINDOW
    task automatic fill_banks;
        integer w_groups, ia_tile, ia_win, w_group, w_row, credit, lane, want_ia, want_w, ia_urgent;
        reg [IA_BITS-1:0] ia_row;
        w_groups=tiles/reuse_tiles;
        ia_tile=0; ia_win=0;
        w_group=0; w_row=0;
        credit=0;
        first_edge=cycle+1;
        while (ia_tile<tiles || w_group<w_groups) begin
            want_ia=(ia_tile<tiles) && (ia_tile<released+2);
            want_w=(w_group<w_groups) && (w_group<2 || released>=(w_group-1)*reuse_tiles);
            if (!want_ia && !want_w) begin
                serving=0;
                credit=0;
                @(negedge clk);
            end else begin
                serving=1;
                credit=credit+service;
                // Prioritize whichever stream is needed at an earlier tile by run_core.
                ia_urgent=want_ia && (!want_w || ia_tile<w_group*reuse_tiles ||
                          (ia_tile==w_group*reuse_tiles &&
                           (ia_win*16<=w_row || credit>=IA_WINDOW_BYTES+W_BYTES)));
                if (want_ia && credit>=IA_WINDOW_BYTES &&
                    (ia_urgent || credit>=IA_WINDOW_BYTES+W_BYTES)) begin
                    tile_bank=ia_tile%2;
                    ia_write_k=ia_win*16;
                    act_data='0;
                    for (lane=0;lane<16 && ia_win*16+lane<k;lane++) begin
                        if ($fscanf(act_fd,"%h",ia_row)!=1) $fatal(1,"short IA stream");
                        act_data[IA_BITS*lane +: IA_BITS]=ia_row;
                    end
                    act_we=1;
                    ia_win++;
                    if (ia_win==ia_windows) begin
                        ia_win=0;
                        ia_tile++;
                    end
                    credit-=IA_WINDOW_BYTES;
                end
                if (want_w && credit>=W_BYTES && (!ia_urgent || act_we)) begin
                    weight_tile_bank=w_group%2;
                    if ($fscanf(weight_fd,"%h",weight_data)!=1) $fatal(1,"short W stream");
                    tile_addr=w_row;
                    weight_write=1;
                    w_row++;
                    if (w_row==k) begin
                        w_row=0;
                        w_group++;
                    end
                    credit-=W_BYTES;
                end
                want_ia=(ia_tile<tiles) && (ia_tile<released+2);
                credit=credit % ((ia_tile<tiles && (want_ia || w_group==w_groups)) ? IA_WINDOW_BYTES : W_BYTES);
                @(negedge clk);
                act_we=0;
                weight_write=0;
            end
        end
        serving=0;
    endtask
    `else
    task automatic fill_banks;
        integer t, row, credit;
        credit=0;
        // Include the service time of the very first row in the timing window.
        first_edge=cycle+1;
        for (t=0;t<tiles;t++) begin
            while(t>=released+2) begin
                credit=0;
                @(negedge clk);
            end
            tile_bank=t%2;
            serving=1;
            for(row=0;row<k;row++) begin
                credit=credit+service;
                while (credit<ROW_BYTES) begin
                    @(negedge clk);
                    credit=credit+service;
                end
                credit=credit-ROW_BYTES;
                if ($fscanf(act_fd,"%h",act_data)!=1 || $fscanf(weight_fd,"%h",weight_data)!=1)
                    $fatal(1,"short operand stream at tile %0d row %0d",t,row);
                tile_addr=row;
                act_we=1;
                @(negedge clk);
                act_we=0;
            end
            serving=0;
        end
    endtask
    `endif
    task automatic run_core;
        integer t,g;
        for(t=0;t<tiles;t++) begin
            // Use observed posedge handshakes to avoid races between drivers.
            while(ia_loaded<=t || w_loaded<=t/reuse_tiles) @(negedge clk);
            for(g=0;g<4;g++) begin
`ifndef V2_ACC_SNAPSHOT
                while(!cmd_ready) @(negedge clk);
`endif
                compute_bank={1'((t/reuse_tiles)%2),1'(t%2),12'd0,10'd0};
                compute=1; first_tile=(g==0); digit_plane=g;
`ifdef V2_ACC_SNAPSHOT
                // Ready depends on command type and ownership of A/B.
                @(posedge clk);
                while (!cmd_ready) @(posedge clk);
                @(negedge clk); compute=0; drain=1;
                @(posedge clk);
                while (!cmd_ready) @(posedge clk);
                @(negedge clk); drain=0;
`else
                @(negedge clk); compute=0;
                while(!cmd_ready) @(negedge clk);
                drain=1; @(negedge clk); drain=0;
`endif
            end
        end
    endtask
    initial begin
        if (!$value$plusargs("tiles=%d",tiles) ||
            !$value$plusargs("skip=%d",mode) || !$value$plusargs("issues=%d",target_issues)) $fatal;
        // One elaborated RTL binary serves all k_last values on this geometry.
        if (!$value$plusargs("k=%d",k)) k=K;
        if (k<1 || k>768 || C%LANES || C%2) $fatal(1,"unsupported replay shape");
        ia_windows=(k+15)/16;
        act_fd=$fopen("act.mem","r"); weight_fd=$fopen("weight.mem","r");
        golden=$fopen("plane.mem","r");
        if (!act_fd || !weight_fd || !golden) $fatal;
        if (!$value$plusargs("gbps=%d",gbps) || gbps<1) $fatal(1,"missing input rate");
        if (!$value$plusargs("reuse_tiles=%d",reuse_tiles)) reuse_tiles=1;
        if (reuse_tiles<1) $fatal(1,"invalid reuse_tiles");
        if (tiles%reuse_tiles || (!IA_WINDOW && reuse_tiles!=1))
            $fatal(1,"invalid group size for replay or bank");
        service=5*gbps;
        if (service>(IA_WINDOW ? IA_WINDOW_BYTES+W_BYTES : ROW_BYTES))
            service=IA_WINDOW ? IA_WINDOW_BYTES+W_BYTES : ROW_BYTES;
`ifdef V2_ACC_SNAPSHOT
        if ($value$plusargs("stall_first=%d",stall_requested))
            stall_remaining=stall_requested;
`endif
        skip_enable=mode;
        repeat(24) @(negedge clk); // allow netlist GSR to expire
        rst=0;
        for(integer c=0;c<C;c++) begin cfg_we=1; cfg_col=c; @(negedge clk); end
        cfg_we=0;
        fork
            fill_banks();
            run_core();
        join
        while(drained<4*tiles) @(negedge clk);
        if(beats!=tiles*4*BEATS || writes!=(tiles/reuse_tiles)*k || completed_planes!=4*tiles) $fatal(1,"incomplete output");
        if(ia_loaded!=tiles || w_loaded!=tiles/reuse_tiles || released!=tiles || drained!=4*tiles) $fatal(1,"incomplete schedule");
        if(ia_writes!=tiles*(IA_WINDOW ? ((k+15)/16) : k)) $fatal(1,"IA write count mismatch");
        $display("INPUT_WRITES ia=%0d weight=%0d",ia_writes,writes);
        if(issues!=target_issues) $fatal(1,"issue count mismatch");
        $display("CONCURRENT issues=%0d output_beats=%0d",issues_while_draining,beats_while_computing);
        $display("OVERLAP compute_drain=%0d load_both=%0d blocked_snapshot=%0d stalled=%0d",
                 compute_drain,load_both,blocked_snapshot,stalled);
`ifdef V2_ACC_SNAPSHOT
        if (stall_requested>0 && (stalled!=stall_requested || !blocked_snapshot || !compute_drain))
            $fatal(1,"backpressure test did not cover full B, waiting A and overlapping commands");
`endif
        result=$fopen("metrics.txt","w");
        // End at the edge sampling drain_done; time bounds are clock periods.
        if (compute_cycles+drain_cycles-compute_drain+load_only+control != cycle-first_edge+1 ||
            load_only+load_compute+load_drain-load_both != load_service_cycles) $fatal(1,"cycle accounting");
        $fdisplay(result,"%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                  first_edge-1,cycle,issues,compute_cycles,drain_cycles,load_only,control,
                  load_compute,load_drain,writes);
        $fclose(result);
        repeat(3) @(negedge clk); // include the final drain_done sampling cycle in SAIF
        $display("BW_PASS");
        $finish;
    end
endmodule
