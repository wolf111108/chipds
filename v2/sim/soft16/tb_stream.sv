// Stream paired operand rows into the same core ports as the Phase P replay.
`timescale 1ns/1ps
module tb_bw;
    localparam LANES=`SOFT_LANES, GROUPS=256/LANES, BEATS=8*GROUPS;
    parameter K=`BW_K;
    localparam ROW_BYTES = 8 + 128;
    integer gbps, service;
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
    reg [9:0] ia_write_k=0;
    reg [1023:0] act_data=0;
    `else
    localparam IA_WINDOW = 0;
    wire weight_write = act_we;
    wire [9:0] ia_write_k = tile_addr;
    reg [63:0] act_data=0;
    `endif
    reg [1023:0] weight_data=0;
`ifdef BW_REGISTERED_FIXTURE
    `include "fixture.svh"
`else
    v2_gemm_core
`ifndef BW_NETLIST
        #(.P(8),.C(256),.K_MAX(768),.ROW_DRAIN_LANES(LANES),.RESIDENT_TILES(2),.IA_WINDOW_WRITE(IA_WINDOW))
`endif
        core(.weight_we(weight_write),.weight_bank(tile_bank),.act_bank(tile_bank),.weight_addr(12'(tile_addr)),
        .act_addr(14'(ia_write_k)),.k_last(10'(K-1)),.cfg_exp(7'd0),.weight_code(digit_plane),
        .out_ready(1'b1),.out_acc(),.out_fp32(),.*);
`endif

    integer cycle=0, issues=0, beats=0, tiles, first_edge=0, loaded=0,released=0;
    integer act_fd, weight_fd, golden, result, mode, target_issues;
    integer completed_planes=0, drained=0;
    integer compute_cycles=0, drain_cycles=0, load_only=0, control=0;
    integer load_compute=0, load_drain=0, load_service_cycles=0;
    integer ia_writes=0, writes=0, active_bank=0;
    reg computing=0, draining=0, serving=0;
    reg [32*LANES-1:0] acc_ref,fp_ref;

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
            if (tile_addr==K-1) loaded++;
        end
        if (first_edge>0 && cycle>=first_edge && (drained<tiles*4 || drain_done)) begin
            if (computing && draining) $fatal(1,"overlapping core commands");
            if (computing) compute_cycles++;
            else if (draining) drain_cycles++;
            else if (serving) load_only++;
            else control++;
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
        if (out_valid) begin
            if (out_lane_mask !== {LANES{1'b1}} || out_last !== (beats%BEATS==BEATS-1))
                $fatal(1,"bad vector metadata");
            if ($fscanf(golden,"%h %h",acc_ref,fp_ref)!=2 ||
                out_row!==3'(7-beats%8) || out_col!==8'((beats%BEATS)/8) ||
                acc_ref!==out_acc_vec || fp_ref!==out_fp32_vec)
                $fatal(1,"mismatch tile=%0d plane=%0d beat=%0d",beats/(4*BEATS),(beats/BEATS)%4,beats%BEATS);
            beats++;
        end
    end
    initial begin
        wait(first_edge>0);
        repeat(tiles*(K*100+500)+1000) @(negedge clk);
        $fatal(1,"sweep watchdog");
    end
    `ifdef BW_IA_WINDOW
    task automatic fill_banks;
        integer t, row, next_ia, credit, lane;
        reg [63:0] ia_row;
        credit=0;
        first_edge=cycle+1;
        for (t=0;t<tiles;t++) begin
            while (t>=released+2) begin
                credit=0;
                @(negedge clk);
            end
            tile_bank=t%2;
            serving=1;
            row=0;
            next_ia=0;
            while (row<K) begin
                credit=credit+service;
                // Reserve the IA window before its first W row. Both ports may fire.
                if (next_ia<K && credit>=128 && (next_ia<=row || credit>=256)) begin
                    ia_write_k=next_ia;
                    act_data='0;
                    for (lane=0;lane<16 && next_ia+lane<K;lane++) begin
                        if ($fscanf(act_fd,"%h",ia_row)!=1) $fatal(1,"short IA stream");
                        act_data[64*lane +: 64]=ia_row;
                    end
                    act_we=1;
                    next_ia+=16;
                    credit-=128;
                end
                if (row<next_ia && credit>=128) begin
                    if ($fscanf(weight_fd,"%h",weight_data)!=1) $fatal(1,"short W stream");
                    tile_addr=row;
                    weight_write=1;
                    row++;
                    credit-=128;
                end
                // Only fractional beat credit carries; unused whole beats aren't banked.
                credit=credit%128;
                @(negedge clk);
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
                while(!cmd_ready) @(negedge clk);
                compute_bank={t[0],22'b0}; compute=1; first_tile=(g==0); digit_plane=g;
                @(negedge clk); compute=0;
                while(!cmd_ready) @(negedge clk);
                drain=1; @(negedge clk); drain=0;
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
        service=5*gbps;
        if (service>(IA_WINDOW ? 256 : ROW_BYTES)) service=IA_WINDOW ? 256 : ROW_BYTES;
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
        if(beats!=tiles*4*BEATS || writes!=tiles*K || completed_planes!=4*tiles) $fatal(1,"incomplete output");
        if(ia_writes!=tiles*(IA_WINDOW ? ((K+15)/16) : K)) $fatal(1,"IA write count mismatch");
        $display("INPUT_WRITES ia=%0d weight=%0d",ia_writes,writes);
        if(issues!=target_issues) $fatal(1,"issue count mismatch");
        result=$fopen("metrics.txt","w");
        // End at the edge sampling drain_done; time bounds are clock periods.
        if (compute_cycles+drain_cycles+load_only+control != cycle-first_edge+1 ||
            load_only+load_compute+load_drain != load_service_cycles) $fatal(1,"cycle accounting");
        $fdisplay(result,"%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                  first_edge-1,cycle,issues,compute_cycles,drain_cycles,load_only,control,
                  load_compute,load_drain,writes);
        $fclose(result);
        repeat(3) @(negedge clk); // include the final drain_done sampling cycle in SAIF
        $display("BW_PASS");
        $finish;
    end
endmodule
