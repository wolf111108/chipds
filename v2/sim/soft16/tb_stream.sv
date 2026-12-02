// Stream paired operand rows into the same core ports as the Phase P replay.
`timescale 1ns/1ps
module tb_bw;
    localparam LANES=`SOFT_LANES, GROUPS=256/LANES, BEATS=8*GROUPS;
    parameter K=`BW_K;
    localparam ROW_BYTES = 8 + 128;
    localparam IA_WINDOWS = (K+15)/16;
    integer gbps, service, reuse_tiles=1;
    reg group_loaded=0;
    reg clk=0, rst=1;
    always #2.5 clk=~clk;
    reg cfg_we=0, compute=0, drain=0;
    reg [22:0] compute_bank=0;
    reg first_tile=0, skip_enable=0;
    reg [1:0] digit_plane=0;
    reg [7:0] cfg_col=0;
    wire cmd_ready,compute_done,drain_done,issue_valid,out_valid,out_last;
    wire [2:0] out_row;
    wire [7:0] out_col;
    wire [LANES-1:0] out_lane_mask;
    wire [32*LANES-1:0] out_acc_vec,out_fp32_vec;
    reg act_we=0, tile_bank=0;
    reg [9:0] tile_addr=0;
    `ifdef BW_IA_WINDOW
    localparam IA_WINDOW = 1;
    reg weight_write=0;
    reg [13:0] ia_write_k=0;
    reg [1023:0] act_data=0;
    `else
    localparam IA_WINDOW = 0;
    wire weight_write = act_we;
    wire [9:0] ia_write_k = tile_addr;
    reg [63:0] act_data=0;
    `endif
    reg [1023:0] weight_data=0;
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
        #(.P(8),.C(256),.K_MAX(768),.ROW_DRAIN_LANES(LANES),.RESIDENT_TILES(2),.IA_WINDOW_WRITE(IA_WINDOW))
`endif
        core(.weight_we(weight_write),.weight_bank(tile_bank),.act_bank(tile_bank),.weight_addr(12'(tile_addr)),
        .act_addr(14'(ia_write_k)),.k_last(10'(K-1)),.cfg_exp(7'd0),.weight_code(digit_plane),
        .out_ready(sink_ready),.out_acc(),.out_fp32(),.*);
`endif

    bit trace_pv_windows;
    initial trace_pv_windows = $test$plusargs("pv_windows");
    integer cycle=0, issues=0, beats=0, tiles, first_edge=0, loaded=0,released=0;
    integer act_fd, weight_fd, golden, result, mode, target_issues;
    integer completed_planes=0, drained=0;
    integer compute_cycles=0, drain_cycles=0, load_only=0, control=0;
    integer load_compute=0, load_drain=0, load_service_cycles=0;
    integer ia_writes=0, writes=0, active_bank=0;
    reg computing=0, draining=0, serving=0;
    reg [32*LANES-1:0] acc_ref,fp_ref;
    integer issues_while_draining=0, beats_while_computing=0;
    integer compute_drain=0, load_both=0, blocked_snapshot=0, stalled=0;
`ifdef V2_ACC_SNAPSHOT
    // Check valid, metadata and both vectors on every edge following a stalled beat.
    localparam PAYLOAD_BITS=3+8+1+LANES+64*LANES;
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
            active_bank=compute_bank[22];
        end
        if (drain && cmd_ready) draining=1;
        if ((act_we || weight_write) && computing && tile_bank==active_bank)
            $fatal(1,"active bank write");
        if (act_we) begin
            if (IA_WINDOW && ia_write_k%16 != 0) $fatal(1,"unaligned IA window");
            ia_writes++;
        end
        if (weight_write) begin
            writes++;
            if (!IA_WINDOW && tile_addr==K-1) loaded++;
        end
        if (group_loaded) loaded+=reuse_tiles;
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
                     cycle,loaded,completed_planes,drained,issues,beats);
        if (issue_valid) issues=issues+1;
        if (out_valid && sink_ready) begin
            if (out_lane_mask !== {LANES{1'b1}} || out_last !== (beats%BEATS==BEATS-1))
                $fatal(1,"metadata beat=%0d mask=%h last=%b",beats,out_lane_mask,out_last);
            if ($fscanf(golden,"%h %h",acc_ref,fp_ref)!=2)
                $fatal(1,"short plane.mem at output beat=%0d",beats);
            if (out_row!==3'(7-beats%8) || out_col!==8'((beats%BEATS)/8))
                $fatal(1,"coordinate beat=%0d expected=(%0d,%0d) actual=(%0d,%0d)",
                       beats,7-beats%8,(beats%BEATS)/8,out_row,out_col);
            if (acc_ref!==out_acc_vec || fp_ref!==out_fp32_vec) begin
                for (integer lane=0;lane<LANES;lane++) begin
                    if (acc_ref[32*lane +: 32]!==out_acc_vec[32*lane +: 32] ||
                        fp_ref[32*lane +: 32]!==out_fp32_vec[32*lane +: 32]) begin
`ifdef BW_REGISTERED_FIXTURE
                        $display("DUT port lane=%0d ACC=%h FP32=%h",lane,
                                 core.u_dut.out_acc_vec[32*lane +: 32],core.u_dut.out_fp32_vec[32*lane +: 32]);
`endif
                        $fatal(1,"mismatch tile=%0d plane=%0d beat=%0d lane=%0d ACC exp=%h got=%h FP32 exp=%h got=%h",
                               beats/(4*BEATS),(beats/BEATS)%4,beats%BEATS,lane,
                               acc_ref[32*lane +: 32],out_acc_vec[32*lane +: 32],
                               fp_ref[32*lane +: 32],out_fp32_vec[32*lane +: 32]);
                    end
                end
            end
            beats++;
        end
        // Observe after the scoreboard and cycle counters update on this edge.
        if (trace_pv_windows && first_edge>0 &&
            ((group_loaded && loaded==reuse_tiles) || (drain_done && drained%4==0)))
            $display("PV_POINT %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                     drained/4, cycle, issues, beats, compute_cycles, drain_cycles, compute_drain,
                     load_only, control, ia_writes, writes, load_service_cycles, drained);
    end
    initial begin
        wait(first_edge>0);
        repeat(tiles*(K*100+500)+1000) @(negedge clk);
        $fatal(1,"sweep watchdog");
    end
    `ifdef BW_IA_WINDOW
    task automatic fill_banks;
        integer t, row, ia_window_idx, credit, lane, offset_k;
        reg [63:0] ia_row;
        credit=0;
        first_edge=cycle+1;
        for (t=0;t<tiles;t+=reuse_tiles) begin
            while (t>=2*reuse_tiles && released<t-reuse_tiles) begin
                credit=0;
                @(negedge clk);
            end
            tile_bank=(t/reuse_tiles)%2;
            serving=1;
            row=0;
            ia_window_idx=0;
            while (row<K || ia_window_idx<IA_WINDOWS*reuse_tiles) begin
                credit=credit+service;
                // Reserve the IA window before its first W row. Both ports may fire.
                if (ia_window_idx<IA_WINDOWS*reuse_tiles && credit>=128 &&
                    (ia_window_idx*16<=row || row==K || credit>=256)) begin
                    ia_write_k=ia_window_idx*16;
                    offset_k=(ia_window_idx%IA_WINDOWS)*16;
                    act_data='0;
                    for (lane=0;lane<16 && offset_k+lane<K;lane++) begin
                        if ($fscanf(act_fd,"%h",ia_row)!=1) $fatal(1,"short IA stream");
                        act_data[64*lane +: 64]=ia_row;
                    end
                    act_we=1;
                    ia_window_idx++;
                    credit-=128;
                end
                if (row<K && row<ia_window_idx*16 && credit>=128) begin
                    if ($fscanf(weight_fd,"%h",weight_data)!=1) $fatal(1,"short W stream");
                    tile_addr=row;
                    weight_write=1;
                    row++;
                    credit-=128;
                end
                // Only fractional beat credit carries; unused whole beats aren't banked.
                credit=credit%128;
                group_loaded=(row==K && ia_window_idx==IA_WINDOWS*reuse_tiles);
                @(negedge clk);
                group_loaded=0;
                act_we=0;
                weight_write=0;
            end
            serving=0;
        end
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
            for(row=0;row<K;row++) begin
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
            while(loaded<=t) @(negedge clk);
            for(g=0;g<4;g++) begin
`ifndef V2_ACC_SNAPSHOT
                while(!cmd_ready) @(negedge clk);
`endif
                compute_bank={1'((t/reuse_tiles)%2),12'd0,10'((t%reuse_tiles)*IA_WINDOWS)};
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
        act_fd=$fopen("act.mem","r"); weight_fd=$fopen("weight.mem","r");
        golden=$fopen("plane.mem","r");
        if (!act_fd || !weight_fd || !golden) $fatal;
        if (!$value$plusargs("gbps=%d",gbps) || gbps<1) $fatal(1,"missing input rate");
        if (!$value$plusargs("reuse_tiles=%d",reuse_tiles)) reuse_tiles=1;
        if (reuse_tiles<1) $fatal(1,"invalid reuse_tiles");
        if (tiles%reuse_tiles || reuse_tiles*IA_WINDOWS>1024 || (!IA_WINDOW && reuse_tiles!=1))
            $fatal(1,"invalid group size for replay or bank");
        service=5*gbps;
        if (service>(IA_WINDOW ? 256 : ROW_BYTES)) service=IA_WINDOW ? 256 : ROW_BYTES;
`ifdef V2_ACC_SNAPSHOT
        if ($value$plusargs("stall_first=%d",stall_requested))
            stall_remaining=stall_requested;
`endif
        skip_enable=mode;
        repeat(24) @(negedge clk); // allow netlist GSR to expire
        rst=0;
        for(integer c=0;c<256;c++) begin cfg_we=1; cfg_col=c; @(negedge clk); end
        cfg_we=0;
        fork
            fill_banks();
            run_core();
        join
        while(drained<4*tiles) @(negedge clk);
        if(beats!=tiles*4*BEATS || writes!=(tiles/reuse_tiles)*K || completed_planes!=4*tiles) $fatal(1,"incomplete output");
        if(loaded!=tiles || released!=tiles || drained!=4*tiles) $fatal(1,"incomplete schedule");
        if(ia_writes!=tiles*(IA_WINDOW ? ((K+15)/16) : K)) $fatal(1,"IA write count mismatch");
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
