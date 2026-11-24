// Bandwidth is imposed on physical shared-memory reads. Preload is untimed.
`timescale 1ns/1ps
module tb_bw;
    parameter K=`BW_K, STORAGE=183552;
    localparam AW=$clog2(STORAGE);
    reg clk=0, rst=1;
    always #2.5 clk=~clk;
    reg wr_valid=0, load_valid=0, load_bank=0, cfg_we=0, compute=0, drain=0;
    reg compute_bank=0, first_tile=0, skip_enable=0;
    reg [1:0] digit_plane=0;
    reg [7:0] cfg_col=0;
    reg [AW-1:0] wr_word_addr=0,load_act_base=0,load_weight_base=0;
    reg [127:0] wr_data=0;
    wire load_done,load_ready,load_error,wr_ready,cmd_ready,compute_done,drain_done,issue_valid,out_valid,out_last;
    wire [2:0] out_row;
    wire [7:0] out_col;
    wire [31:0] out_lane_mask;
    wire [1023:0] out_acc_vec,out_fp32_vec;
    wire act_we,weight_we,tile_bank;
    wire [9:0] tile_addr;
    wire [63:0] act_data;
    wire [1023:0] weight_data;
    v2_shared_tile_loader #(.P(8),.C(256),.K_MAX(768),.SHARED_WORDS(STORAGE),
        .READ_BYTES_PER_CYCLE(`RATE)) loader(.load_act(1'b1),.load_weight(1'b1),
        .load_k_last(10'(K-1)),.load_busy(),.*);
    v2_gemm_core
`ifndef BW_NETLIST
        #(.P(8),.C(256),.K_MAX(768),.ROW_DRAIN_LANES(32))
`endif
        core(.weight_bank(tile_bank),.act_bank(tile_bank),.weight_addr(tile_addr),
        .act_addr(tile_addr),.k_last(10'(K-1)),.cfg_exp(7'd0),.weight_code(digit_plane),
        .out_ready(1'b1),.out_acc(),.out_fp32(),.*);

    integer cycle=0, issues=0, beats=0, tiles, words, first_edge=0, loaded=0,released=0;
    integer desc, golden, image, result, mode, target_issues;
    integer tile_ref,row_ref,col_ref;
    reg [31:0] acc_ref,fp_ref;
    always @(posedge clk) begin
        cycle=cycle+1;
        if (load_done) loaded++;
        if (drain && cmd_ready) released++;
        if (load_error) $fatal(1,"bad descriptor");
        if (load_valid && load_ready && !first_edge) first_edge=cycle;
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
        integer t;
        for (t=0;t<tiles;t++) begin
            while(t>=released+2) @(negedge clk);
            load_bank=t%2;
            if ($fscanf(desc,"%d %d",load_act_base,load_weight_base)!=2) $fatal;
            load_valid=1;
            @(negedge clk);
            load_valid=0;
            while(!load_done) @(negedge clk);
            @(negedge clk); // load_done has been sampled
        end
    endtask
    task automatic run_core;
        integer t,g;
        for(t=0;t<tiles;t++) begin
            // Use observed posedge handshakes to avoid races between drivers.
            while(loaded<=t) @(negedge clk);
            compute_bank=t%2;
            for(g=0;g<4;g++) begin
                while(!cmd_ready) @(negedge clk);
                compute=1; first_tile=(g==0); digit_plane=g;
                @(negedge clk); compute=0;
            end
            while(!cmd_ready) @(negedge clk);
            drain=1; @(negedge clk); drain=0;
            while(!drain_done) @(negedge clk);
        end
    endtask
    initial begin
        if (!$value$plusargs("tiles=%d",tiles) || !$value$plusargs("words=%d",words) ||
            !$value$plusargs("skip=%d",mode) || !$value$plusargs("issues=%d",target_issues)) $fatal;
        desc=$fopen("desc.txt","r"); golden=$fopen("golden.mem","r"); image=$fopen("image.mem","r");
        if (!desc || !golden || !image || words>STORAGE) $fatal;
        skip_enable=mode;
        repeat(24) @(negedge clk);
        rst=0; @(negedge clk);
        for(integer i=0;i<words;i++) begin
            wr_word_addr=i; wr_valid=1;
            if($fscanf(image,"%h",wr_data)!=1 || !wr_ready) $fatal;
            @(negedge clk);
        end
        wr_valid=0;
        for(integer c=0;c<256;c++) begin cfg_we=1; cfg_col=c; @(negedge clk); end
        cfg_we=0;
        fork
            fill_banks();
            run_core();
        join
        if(beats!=tiles*64) $fatal(1,"incomplete output");
        if(issues!=target_issues) $fatal(1,"issue count mismatch");
        result=$fopen("metrics.txt","w");
        // End at the edge sampling drain_done; time bounds are clock periods.
        $fdisplay(result,"%0d %0d %0d",first_edge-1,cycle+1,issues);
        $fclose(result);
        repeat(3) @(negedge clk); // include the final drain_done sampling cycle in SAIF
        $display("BW_PASS");
        $finish;
    end
endmodule
