// Stream paired operand rows into the same core ports as the Phase P replay.
`timescale 1ns/1ps
module tb_bw;
    parameter K=`BW_K;
    localparam ROW_BYTES = 8 + 128;
    localparam SERVICE = `RATE < ROW_BYTES ? `RATE : ROW_BYTES;
    reg clk=0, rst=1;
    always #2.5 clk=~clk;
    reg cfg_we=0, compute=0, drain=0;
    reg compute_bank=0, first_tile=0, skip_enable=0;
    reg [1:0] digit_plane=0;
    reg [7:0] cfg_col=0;
    wire cmd_ready,compute_done,drain_done,issue_valid,out_valid,out_last;
    wire [2:0] out_row;
    wire [7:0] out_col;
    wire [31:0] out_lane_mask;
    wire [1023:0] out_acc_vec,out_fp32_vec;
    reg act_we=0, tile_bank=0;
    reg [9:0] tile_addr=0;
    reg [63:0] act_data=0;
    reg [1023:0] weight_data=0;
    v2_gemm_core
`ifndef BW_NETLIST
        #(.P(8),.C(256),.K_MAX(768),.ROW_DRAIN_LANES(32))
`endif
        core(.weight_we(act_we),.weight_bank(tile_bank),.act_bank(tile_bank),.weight_addr(tile_addr),
        .act_addr(tile_addr),.k_last(10'(K-1)),.cfg_exp(7'd0),.weight_code(digit_plane),
        .out_ready(1'b1),.out_acc(),.out_fp32(),.*);

    integer cycle=0, issues=0, beats=0, tiles, first_edge=0, loaded=0,released=0;
    integer act_fd, weight_fd, golden, result, mode, target_issues;
    integer completed_planes=0, drained=0;
    integer tile_ref,row_ref,col_ref;
    reg [31:0] acc_ref,fp_ref;
    always @(posedge clk) begin
        cycle=cycle+1;
        if (act_we && tile_addr == K-1) loaded++;
        if (compute_done) begin
            completed_planes++;
            if (completed_planes%4 == 0) released++;
        end
        if (drain_done) drained++;
        if (issue_valid) issues=issues+1;
        if (out_valid) begin
            if (out_lane_mask !== 32'hffffffff || out_last !== (beats%64==63))
                $fatal(1,"bad vector metadata");
            for (integer lane=0;lane<32;lane++) begin
                if ($fscanf(golden,"%d %d %d %h %h",tile_ref,row_ref,col_ref,acc_ref,fp_ref)!=5 ||
                    tile_ref!=beats/64 || out_row!==3'(row_ref) || col_ref!==lane*8+out_col ||
                    acc_ref!==out_acc_vec[lane*32+:32] || fp_ref!==out_fp32_vec[lane*32+:32])
                    $fatal(1,"mismatch beat %0d lane %0d",beats,lane);
            end
            beats++;
        end
    end
    initial begin
        wait(first_edge>0);
        repeat(tiles*(K*100+200)+1000) @(negedge clk);
        $fatal(1,"sweep watchdog");
    end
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
            for(row=0;row<K;row++) begin
                credit=credit+SERVICE;
                while (credit<ROW_BYTES) begin
                    @(negedge clk);
                    credit=credit+SERVICE;
                end
                credit=credit-ROW_BYTES;
                if ($fscanf(act_fd,"%h",act_data)!=1 || $fscanf(weight_fd,"%h",weight_data)!=1)
                    $fatal(1,"short operand stream at tile %0d row %0d",t,row);
                tile_addr=row;
                act_we=1;
                @(negedge clk);
                act_we=0;
            end
        end
    endtask
    task automatic run_core;
        integer t,g;
        for(t=0;t<tiles;t++) begin
            // Use observed posedge handshakes to avoid races between drivers.
            while(loaded<=t) @(negedge clk);
            for(g=0;g<4;g++) begin
                while(!cmd_ready) @(negedge clk);
                compute_bank=t%2; compute=1; first_tile=(g==0); digit_plane=g;
                @(negedge clk); compute=0;
            end
            while(!cmd_ready) @(negedge clk);
            drain=1; @(negedge clk); drain=0;
        end
    endtask
    initial begin
        if (!$value$plusargs("tiles=%d",tiles) ||
            !$value$plusargs("skip=%d",mode) || !$value$plusargs("issues=%d",target_issues)) $fatal;
        act_fd=$fopen("act.mem","r"); weight_fd=$fopen("weight.mem","r");
        golden=$fopen("golden.mem","r");
        if (!act_fd || !weight_fd || !golden) $fatal;
        skip_enable=mode;
        repeat(24) @(negedge clk); // allow netlist GSR to expire
        rst=0;
        for(integer c=0;c<256;c++) begin cfg_we=1; cfg_col=c; @(negedge clk); end
        cfg_we=0;
        fork
            fill_banks();
            run_core();
        join
        while(drained<tiles) @(negedge clk);
        if(beats!=tiles*64) $fatal(1,"incomplete output");
        if(issues!=target_issues) $fatal(1,"issue count mismatch");
        result=$fopen("metrics.txt","w");
        // End at the edge sampling drain_done; time bounds are clock periods.
        $fdisplay(result,"%0d %0d %0d",first_edge-1,cycle,issues);
        $fclose(result);
        repeat(3) @(negedge clk); // include the final drain_done sampling cycle in SAIF
        $display("BW_PASS");
        $finish;
    end
endmodule
