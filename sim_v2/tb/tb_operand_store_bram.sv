// Public-interface scoreboard for bank mapping, latency, reservations and reset.
`timescale 1ns/1ps
`include "config_v2.vh"
module tb_operand_store_bram;
    localparam integer P=`V2_P, C=`V2_C, MW=`V2_TILE_META_W;
    localparam integer BG_WORDS=6*48*P/4, SIGN_WORDS=48*P/8;
    localparam integer W_WORDS=768*C/16, Q_WORDS=C/2;
    reg clk=0;
    always #5 clk=~clk;
    reg rst=1,load_valid=0,load_enable=1,load_rsp_ready=0;
    reg [161:0] load_payload=0;
    wire load_ready,load_rsp_valid,load_idle;
    wire [25:0] load_rsp_payload;
    reg act_req_valid=0,act_rsp_ready=0,w_req_valid=0,w_rsp_ready=0;
    reg [MW-1:0] act_req_payload=0;
    reg [46:0] w_req_payload=0;
    wire act_req_ready,act_rsp_valid,w_req_ready,w_rsp_valid;
    wire [`V2_ACT_RSP_W-1:0] act_rsp_payload;
    wire [`V2_W_RSP_W-1:0] w_rsp_payload;
    wire [64*C-1:0] qtable;
    operand_store dut (
        .clk(clk),.rst(rst),.load_valid(load_valid),.load_ready(load_ready),
        .load_payload(load_payload),.load_rsp_valid(load_rsp_valid),
        .load_rsp_ready(load_rsp_ready),.load_rsp_payload(load_rsp_payload),
        .load_enable(load_enable),.load_idle(load_idle),
        .act_req_valid(act_req_valid),.act_req_ready(act_req_ready),.act_req_payload(act_req_payload),
        .act_rsp_valid(act_rsp_valid),.act_rsp_ready(act_rsp_ready),.act_rsp_payload(act_rsp_payload),
        .w_req_valid(w_req_valid),.w_req_ready(w_req_ready),.w_req_payload(w_req_payload),
        .w_rsp_valid(w_rsp_valid),.w_rsp_ready(w_rsp_ready),.w_rsp_payload(w_rsp_payload),.qtable(qtable)
    );
    // Flat byte images deliberately retain the external layout, not banked RTL.
    reg [7:0] bg_image[0:BG_WORDS*16-1],sign_image[0:SIGN_WORDS*16-1];
    reg [7:0] weight_image[0:W_WORDS*16-1],q_image[0:Q_WORDS*16-1];
    reg [`V2_ACT_RSP_W-1:0] act_expected[0:2047];
    reg [`V2_W_RSP_W-1:0] w_expected[0:2047];
    integer act_cycle[0:2047],w_cycle[0:2047];
    integer ah=0,at=0,wh=0,wt=0,cycle=0,act_count=0,weight_count=0;
    integer cancelled=0,blocked_cycles=0,overlap_cycles=0,seed=1,ignored,fault=0;
    bit af,wf;
    reg [31:0] rng;
    function automatic [31:0] random_word;
        rng=rng^(rng<<13);rng=rng^(rng>>17);rng=rng^(rng<<5);return rng;
    endfunction
    function automatic integer words(input integer region);
        case(region) 0:return BG_WORDS;1:return SIGN_WORDS;2:return W_WORDS;3:return Q_WORDS;endcase
        return 0;
    endfunction
    function automatic [MW-1:0] act_tag(input integer ordinal);
        reg [MW-1:0] tag;
        tag=0;tag[15:0]=16'h7142;tag[31:16]=16'(ordinal);
        tag[32]=1'(ordinal);tag[35:33]=3'((ordinal/48)%6);
        tag[41:36]=6'(ordinal%48);tag[51:42]=10'((ordinal%48)*16);
        tag[52+:P]='1;tag[52+P+:16]='1;tag[MW-1]=1'(ordinal%7==0);
        return tag;
    endfunction
    function automatic [46:0] weight_tag(input integer ordinal);
        // Descending K visits every row including both bounds.
        return {10'(767-ordinal%768),3'(ordinal%6),16'(ordinal),2'(ordinal%4),16'h7142};
    endfunction
    task automatic step;
        reg [`V2_BG_BITS-1:0] raw;
        reg [`V2_SIGN_BITS-1:0] signs;
        reg [8*C-1:0] weight;
        integer g,seg,bit_addr,k;
        @(posedge clk);
        cycle++;
        af=!rst && act_req_valid && act_req_ready;
        wf=!rst && w_req_valid && w_req_ready;
        if (rst) begin
            cancelled+=(at-ah)+(wt-wh);ah=0;at=0;wh=0;wt=0;
        end else begin
            if (act_rsp_valid && act_rsp_ready) begin
                if (ah==at || cycle-act_cycle[ah]<2 || act_rsp_payload!==act_expected[ah])
                    $fatal(1,"STORE_MISMATCH ACT response/latency cycle=%0d",cycle);
                ah++;act_count++;
            end
            if (w_rsp_valid && w_rsp_ready) begin
                if (wh==wt || cycle-w_cycle[wh]<2 || w_rsp_payload!==w_expected[wh])
                    $fatal(1,"STORE_MISMATCH WEIGHT response/latency cycle=%0d",cycle);
                wh++;weight_count++;
            end
            if (af) begin
                g=int'(act_req_payload[35:33]);seg=int'(act_req_payload[41:36]);
                for (int lane=0;lane<P*16;lane++) begin
                    bit_addr=(g*48+seg)*P*32+2*lane;
                    raw[2*lane+:2]=(bg_image[bit_addr/8]>>(bit_addr%8));
                    bit_addr=seg*P*16+lane;
                    signs[lane]=(sign_image[bit_addr/8]>>(bit_addr%8));
                end
                act_expected[at]={signs,raw,act_req_payload};
                if (fault) begin act_expected[at][MW]=~act_expected[at][MW];fault=0;end
                act_cycle[at]=cycle;at++;
            end
            if (wf) begin
                k=int'(w_req_payload[46:37]);
                for (int c=0;c<C;c++)weight[8*c+:8]=weight_image[k*C+c];
                w_expected[wt]={weight,w_req_payload};w_cycle[wt]=cycle;wt++;
            end
            if (af && wf) overlap_cycles++;
            if ((act_req_valid && !act_req_ready)||(w_req_valid && !w_req_ready))blocked_cycles++;
            if (at-ah>2 || wt-wh>4)$fatal(1,"STORE reservation capacity exceeded");
        end
        #1;
        if (rst) begin
            if (act_rsp_valid || w_rsp_valid || load_rsp_valid)$fatal(1,"STORE reset did not flush valid");
        end else begin
            // E2 must publish the reserved response, irrespective of ready.
            if (ah<at && cycle-act_cycle[ah]>=1) begin
                if (!act_rsp_valid || act_rsp_payload!==act_expected[ah])
                    $fatal(1,"STORE_MISMATCH ACT E2 publication or stalled payload cycle=%0d",cycle);
            end else if(act_rsp_valid)$fatal(1,"STORE early/unsolicited ACT response");
            if (wh<wt && cycle-w_cycle[wh]>=1) begin
                if (!w_rsp_valid || w_rsp_payload!==w_expected[wh])
                    $fatal(1,"STORE_MISMATCH WEIGHT E2 publication or stalled payload cycle=%0d",cycle);
            end else if(w_rsp_valid)$fatal(1,"STORE early/unsolicited WEIGHT response");
        end
        if(cycle>150000)$fatal(1,"STORE_TIMEOUT");
        @(negedge clk);
    endtask
    task automatic write_word(input integer region,address,input reg[127:0]data,input reg[15:0]mask);
        reg [25:0] response;
        bit valid_address;
        valid_address=address<words(region);
        response={8'(valid_address?0:1),16'(address),2'(region)};
        load_payload={mask,data,16'(address),2'(region)};load_valid=1;load_rsp_ready=0;
        #1;if(!load_ready)$fatal(1,"STORE load not admitted");
        step();load_valid=0;
        if(!load_rsp_valid || load_rsp_payload!==response || load_idle)$fatal(1,"STORE load response valid=%b idle=%b got=%h expected=%h addr=%0d",load_rsp_valid,load_idle,load_rsp_payload,response,address);
        if(valid_address)for(int b=0;b<16;b++)if(mask[b])begin
            case(region)
                0:bg_image[16*address+b]=data[8*b+:8];
                1:sign_image[16*address+b]=data[8*b+:8];
                2:weight_image[16*address+b]=data[8*b+:8];
                3:q_image[16*address+b]=data[8*b+:8];
            endcase
        end
        if(address==0)begin
            repeat(3)begin step();if(load_rsp_payload!==response || !load_rsp_valid)$fatal(1,"STORE load hold");end
        end
        load_rsp_ready=1;step();load_rsp_ready=0;
        if(!load_idle)$fatal(1,"STORE load_idle");
    endtask
    task automatic check_qtable;
        for(int b=0;b<C*8;b++)if(qtable[8*b+:8]!==q_image[b])$fatal(1,"STORE qtable byte=%0d",b);
    endtask
    task automatic drain;
        act_req_valid=0;w_req_valid=0;act_rsp_ready=1;w_rsp_ready=1;
        while(ah<at || wh<wt)step();
        repeat(3)step();
    endtask
    integer ai,wi;
    reg [127:0] data;
    initial begin
        ignored=$value$plusargs("SEED=%d",seed);rng=32'(seed);
        ignored=$value$plusargs("FAULT_EXPECTED=%d",fault);
        @(negedge clk);step();rst=0;step();
        for(int region=0;region<4;region++)begin
            for(int address=0;address<words(region);address++)begin
                data={random_word(),random_word(),random_word(),random_word()};
                write_word(region,address,data,16'hffff);
            end
            // Exercise every byte-enable at bank boundaries, first/last words.
            for(int b=0;b<18;b++)begin
                data={random_word(),random_word(),random_word(),random_word()};
                write_word(region,b%2==0?0:words(region)-1,data,
                    b<16?(16'h1<<b):(b==16?16'h0000:16'hffff));
            end
            write_word(region,words(region),'1,16'hffff); // no write on invalid address
        end
        check_qtable();load_enable=0;load_valid=1;step();
        if(load_ready || load_rsp_valid)$fatal(1,"STORE accepted busy load");
        load_valid=0;
        // Both consumers stalled: fill ACT=2 and W=4 independently.
        act_req_valid=1;w_req_valid=1;ai=0;wi=0;
        repeat(10)begin
            act_req_payload=act_tag(ai);w_req_payload=weight_tag(wi);
            step();if(af)ai++;if(wf)wi++;
        end
        if(ai!=2 || wi!=4 || act_req_ready || w_req_ready)$fatal(1,"STORE credit fill");
        // W drains while ACT remains held, then ACT drains.
        w_req_valid=0;act_req_valid=0;w_rsp_ready=1;repeat(8)step();
        if(wh!=wt || ah!=0 || !act_rsp_valid)$fatal(1,"STORE independent ports");
        drain();
        // Read every BG tile and every weight row, with request bubbles and stalls.
        ai=0;wi=0;act_req_valid=0;w_req_valid=0;
        while(ai<288 || wi<768)begin
            if(!act_req_valid && ai<288)begin act_req_valid=(random_word()%4)!=0;act_req_payload=act_tag(ai);end
            if(!w_req_valid && wi<768)begin w_req_valid=(random_word()%4)!=0;w_req_payload=weight_tag(wi);end
            act_rsp_ready=(random_word()%4)==0;w_rsp_ready=(random_word()%3)!=0;
            step();
            if(af)begin ai++;act_req_valid=0;end
            if(wf)begin wi++;w_req_valid=0;end
        end
        drain();
        // Reset once with E1 reads in flight, and once with E2 responses stalled.
        for(int phase=0;phase<2;phase++)begin
            act_rsp_ready=0;w_rsp_ready=0;act_req_valid=1;w_req_valid=1;
            act_req_payload=act_tag(287);w_req_payload=weight_tag(0);step();
            act_req_valid=0;w_req_valid=0;
            if(phase==1)step();
            rst=1;step();rst=0;step();check_qtable();
            act_req_valid=1;w_req_valid=1;step();drain();
        end
        if(act_count!=292 || weight_count!=774 || cancelled!=4 || blocked_cycles==0 || overlap_cycles==0)
            $fatal(1,"STORE incomplete counts act=%0d weight=%0d cancelled=%0d",act_count,weight_count,cancelled);
        $display("SIM_V2_STORE_BRAM_PASS P=%0d C=%0d act=%0d weight=%0d cancelled=%0d blocked=%0d overlap=%0d cycles=%0d",
            P,C,act_count,weight_count,cancelled,blocked_cycles,overlap_cycles,cycle);
        $finish;
    end
    initial begin #2000000; $fatal(1,"STORE_TIMEOUT");end
endmodule
