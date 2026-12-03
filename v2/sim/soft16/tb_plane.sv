// One live core, two operand halves, four independent drains per output tile.
`timescale 1ns/1ps
module tb_plane;
    localparam LANES=`SOFT_LANES, GROUPS=256/LANES, BEATS=8*GROUPS;
    parameter K=`SOFT_K;
    localparam A_STRIDE=((K+15)/16)*16;
    // Cap the regression batch at two tiles, leaving room to exercise top addresses.
    localparam PAGE=2;
    reg clk=0, rst=1;
    always #2.5 clk=~clk;
    reg act_we=0,weight_we=0,act_bank=0,weight_bank=0;
    reg [13:0] act_addr;
    reg [11:0] weight_addr;
    reg [63:0] act_data;
    reg [1023:0] weight_data;
    reg compute=0,drain=0,cfg_we=0,skip_enable=0,out_ready=1;
    reg [7:0] cfg_col;
    reg [1:0] digit_plane=0;
    reg [23:0] compute_bank;
    wire cmd_ready,compute_done,drain_done,issue_valid,out_valid,out_last;
    wire [2:0] out_row;
    wire [7:0] out_col;
    wire [LANES-1:0] out_lane_mask;
    wire [32*LANES-1:0] out_acc_vec,out_fp32_vec;
    v2_gemm_core #(.P(8),.C(256),.K_MAX(768),.ROW_DRAIN_LANES(LANES),.RESIDENT_TILES(2))
        dut(.first_tile(1'b0),.weight_code(2'b11),.cfg_exp(7'(int'(cfg_col)%9-4)),.k_last(10'(K-1)),
            .out_acc(),.out_fp32(),.*);

    integer tiles,af,wf,gf,target_issues,mode;
    integer loaded_pages=0, released_pages=0, drains=0, beats=0, issues=0;
    integer overlap=0, ticks=0;
    reg computing=0, active_a_half=0, active_w_half=0;
    reg [32*LANES-1:0] acc_ref, fp_ref;
    function automatic integer a_base(input integer tile);
        a_base=(tile%PAGE==0) ? 0 : 16384-A_STRIDE;
    endfunction
    function automatic integer w_base(input integer tile);
        w_base=(tile%PAGE==0) ? 0 : 4096-K;
    endfunction
    always @(posedge clk) begin
        ticks++;
        if (compute && cmd_ready) begin
            computing=1;
            active_w_half=compute_bank[23];
            active_a_half=compute_bank[22];
        end
        if (act_we && computing) begin
            if (act_bank==active_a_half || (weight_we && weight_bank==active_w_half)) $fatal(1,"active half write");
            overlap++;
        end
        if (compute_done) computing=0;
        if (issue_valid) issues++;
        if (out_valid && out_ready) begin
            if ($fscanf(gf,"%h %h",acc_ref,fp_ref)!=2 ||
                out_acc_vec!==acc_ref || out_fp32_vec!==fp_ref ||
                out_lane_mask!=={LANES{1'b1}} || out_row!==3'(7-beats%8) ||
                out_col!==8'((beats%BEATS)/8) || out_last!==(beats%BEATS==BEATS-1))
                $fatal(1,"bad result tile=%0d plane=%0d beat=%0d",beats/(4*BEATS),(beats/BEATS)%4,beats%BEATS);
            beats++;
        end
        if (drain_done) begin
            drains++;
            if (beats!=drains*BEATS) $fatal(1,"short drain");
        end
    end
    always @(negedge clk) out_ready=(ticks%11!=0); // stalls exercise PE/FIFO handshakes

    task automatic producer;
        integer t,k;
        for(t=0;t<tiles;t++) begin
            while(t/PAGE>=released_pages+2) @(negedge clk);
            act_bank=(t/PAGE)%2; weight_bank=act_bank;
            for(k=0;k<K;k++) begin
                act_addr=a_base(t)+k; weight_addr=w_base(t)+k;
                if($fscanf(af,"%h",act_data)!=1 || $fscanf(wf,"%h",weight_data)!=1)
                    $fatal(1,"short operand stream");
                act_we=1; weight_we=1;
                @(negedge clk);
            end
            act_we=0; weight_we=0;
            if(t%PAGE==PAGE-1 || t+1==tiles) loaded_pages++;
        end
    endtask
    task automatic consumer;
        integer t,g;
        for(t=0;t<tiles;t++) begin
            while(loaded_pages<=t/PAGE) @(negedge clk);
            for(g=0;g<4;g++) begin
                while(!cmd_ready) @(negedge clk);
                compute_bank={1'((t/PAGE)%2),1'((t/PAGE)%2),12'(w_base(t)),10'(a_base(t)/16)};
                digit_plane=g; compute=1;
                @(negedge clk); compute=0;
                while(!cmd_ready) @(negedge clk);
                drain=1; @(negedge clk); drain=0;
                while(drains<=4*t+g) @(negedge clk);
            end
            if(t%PAGE==PAGE-1 || t+1==tiles) released_pages++;
        end
    endtask
    initial begin
        if (!$value$plusargs("tiles=%d",tiles) || !$value$plusargs("skip=%d",mode) ||
            !$value$plusargs("issues=%d",target_issues)) $fatal;
        skip_enable=mode;
        af=$fopen("act.mem","r"); wf=$fopen("weight.mem","r"); gf=$fopen("plane.mem","r");
        if(!af || !wf || !gf) $fatal;
        repeat(5) @(negedge clk); rst=0;
        for(integer c=0;c<256;c++) begin cfg_we=1; cfg_col=c; @(negedge clk); end
        cfg_we=0;
        fork producer(); consumer(); join
        if(issues!=target_issues || drains!=4*tiles || (tiles>PAGE && overlap==0))
            $fatal(1,"issue, drain or overlap mismatch");
        $display("PASS soft16 tiles=%0d drains=%0d issues=%0d overlapping_writes=%0d",tiles,drains,issues,overlap);
        $finish;
    end
    initial begin
        wait(tiles>0);
        repeat(tiles*(12*K+1500)+1000) @(posedge clk);
        $fatal(1,"watchdog");
    end
endmodule
