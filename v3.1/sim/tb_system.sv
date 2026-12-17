module tb_system;
    reg clk=0, rst=1, cmd_qk, cmd_skip;
    reg inject_r=0, inject_b=0, block_w=0;
    reg [31:0] cmd_w='hfc0, cmd_a='h40fc0, cmd_y='h80fc0;
    reg [9:0] cmd_k;
    reg [4:0] cmd_chunks, cmd_shift=6;
    reg [7:0] cmd_groups, cmd_reuse;
    reg [10:0] cmd_len=1018;
    reg [2:0] request=0;
    reg [511:0] payload;
    wire [511:0] readback;
    wire [7:0] status;
    wire [159:0] descriptor = {15'd0,cmd_skip,cmd_qk,cmd_len,cmd_reuse,
        cmd_groups,cmd_shift,cmd_chunks,cmd_k,cmd_y,cmd_a,cmd_w};
    wire done = request[0] == status[0] && !status[2];
    wire error = status[2];
    wire [31:0] araddr;
    wire [7:0] arlen;
    wire arvalid;
    wire arready;
    wire [511:0] rdata;
    wire rlast;
    wire rvalid;
    wire [1:0] rresp;
    wire rid;
    wire rready;
    wire [31:0] awaddr;
    wire [7:0] awlen;
    wire awvalid;
    wire awready;
    wire [511:0] wdata;
    wire wvalid;
    wire wlast;
    wire wready;
    wire bvalid;
    wire [1:0] bresp;
    wire bid;
    wire bready;
    always #2.5 clk=~clk;
    v31_control dut(.*);
    axi_ddr_model ddr(.*);
    integer jobs, src, gold, n, wb, ab, yb, i,j,r,c,g,t,ct,idx,beat;
    reg [7:0] expected;
    reg [511:0] word;
    reg [31:0] held_aw,held_ar;
    reg [7:0] held_awlen,held_arlen;
    reg [512:0] held_w;
    reg stall_aw,stall_ar,stall_w;
    always @(posedge clk) begin
        if (!rst) begin
            if (stall_aw && (!awvalid || {awaddr,awlen} !== {held_aw,held_awlen})) $fatal(1,"AW stability");
            if (stall_ar && (!arvalid || {araddr,arlen} !== {held_ar,held_arlen})) $fatal(1,"AR stability");
            if (stall_w && (!wvalid || {wlast,wdata} !== held_w)) $fatal(1,"W stability");
        end
        stall_aw <= !rst && awvalid && !awready;
        stall_ar <= !rst && arvalid && !arready;
        stall_w <= !rst && wvalid && !wready;
        {held_aw,held_awlen} <= {awaddr,awlen};
        {held_ar,held_arlen} <= {araddr,arlen};
        held_w <= {wlast,wdata};
    end
    task automatic reset_bus;
        rst=1;
        repeat(5) @(negedge clk);
        rst=0;
    endtask
    task automatic submit;
        if (status[1]) $fatal(1,"not ready");
        request = {2'd0,!request[0]};
        @(negedge clk);
    endtask
    initial begin
        jobs=$fopen("jobs.txt","r");
        src=$fopen("input.mem","r");
        gold=$fopen("gold.mem","r");
        n=0;
        repeat(2) @(negedge clk);
        reset_bus();
        payload = {16{32'h7654abcd}};
        request = {2'd2,!request[0]};
        @(negedge clk);
        wait(done || error); @(negedge clk);
        if (error || ddr.early_count!=1) $fatal(1,"manual write");
        request = {2'd1,!request[0]};
        @(negedge clk);
        wait(done || error); @(negedge clk);
        if (error || readback!==payload) $fatal(1,"manual read");
        $display("PASS mailbox read/write");
        while ($fscanf(jobs,"%d%d%d%d%d%d",cmd_k,cmd_chunks,cmd_groups,cmd_reuse,cmd_qk,cmd_skip)==6) begin
            reset_bus();
            wb=2*cmd_k*cmd_chunks*cmd_groups*(cmd_qk?4:1);
            ab=((5*((cmd_k+15)/16)*cmd_chunks+1)/2)*cmd_groups*cmd_reuse;
            yb=cmd_groups*cmd_reuse*(cmd_qk?160:40);
            for(i=0;i<wb+ab;i=i+1) begin
                if ($fscanf(src,"%h",word)!=1) $fatal(1,"input EOF");
                ddr.mem[i<wb ? cmd_w/64+i : cmd_a/64+i-wb]=word;
            end
            for(i=-1;i<=yb;i=i+1) ddr.mem[cmd_y/64+i]='1;
            block_w=n<2;
            submit();
            while (!done && !error) begin
                @(negedge clk);
                if(ddr.cycle>8500) block_w=0;
            end
            if(error || ddr.early_count!=1 || ddr.reads!=wb+ab || ddr.writes!=yb || ddr.bh!=ddr.wt)
                $fatal(1,"completion case %d state=%d read=%d/%d write=%d/%d",n,dut.system_i.state,ddr.reads,wb+ab,ddr.writes,yb);
            if (ddr.mem[cmd_y/64-1]!=='1 || ddr.mem[cmd_y/64+yb]!=='1) $fatal(1,"guard");
            for(t=0;t<cmd_groups*cmd_reuse;t=t+1)
                for(r=0;r<10;r=r+1)
                    for(c=0;c<(cmd_qk?1024:256);c=c+1) begin
                        if ($fscanf(gold,"%h",expected)!=1) $fatal(1,"gold EOF");
                        ct=c/256; g=c%4; j=(c%256)/4;
                        beat=cmd_qk ? t*160+r*16+ct*4+g : t*40+g*10+9-r;
                        word=ddr.mem[cmd_y/64+beat];
                        if (word[8*j+:8]!==expected)
                            $fatal(1,"case=%0d tile=%0d r=%0d col=%0d got=%h want=%h",n,t,r,c,word[8*j+:8],expected);
                    end
            $display("PASS case=%0d K=%0d qk=%0d cycles=%0d R=%0d W=%0d outstanding=%0d/%0d",n,cmd_k,cmd_qk,ddr.cycle,ddr.reads,ddr.writes,ddr.max_rd,ddr.max_wr);
            if (n==1) begin
                submit();
                while (!done && !error) @(negedge clk);
                if (error || ddr.reads!=2*(wb+ab) || ddr.writes!=2*yb)
                    $fatal(1,"restart failed");
                $display("PASS job restart without reset");
            end
            n=n+1;
        end
        if(n!=6) $fatal(1,"missing jobs");
        reset_bus();
        submit();
        wait(ddr.rt != 0); @(negedge clk);
        reset_bus();
        repeat (10) @(negedge clk);
        if (!done || status[1] || ddr.rt || ddr.wt) $fatal(1,"reset while loading");
        $display("PASS reset during load");
        cmd_y=32'hffffffc0;
        submit();
        wait(error); @(negedge clk);
        if(ddr.rt || ddr.wt) $fatal(1,"overflow not rejected");
        cmd_y='h80fc0;
        reset_bus();
        cmd_a=32'hffffffc0;
        submit();
        wait(error); @(negedge clk);
        if(ddr.rt || ddr.wt) $fatal(1,"IA address overflow");
        cmd_a='h40fc0;
        reset_bus();
        cmd_w=32'hffffffc0;
        submit();
        wait(error); @(negedge clk);
        if(ddr.rt || ddr.wt) $fatal(1,"W address overflow");
        cmd_w='hfc0;
        reset_bus();
        // Start output one beat inside the final IA block.
        cmd_y=cmd_a+64*(ab-1);
        submit();
        wait(error); @(negedge clk);
        if(ddr.rt || ddr.wt) $fatal(1,"IA overlap not rejected");
        cmd_y='h80fc0;
        $display("PASS W/IA/output address overflow and IA tail overlap");
        reset_bus();
        inject_r=1;
        submit();
        wait(error); @(negedge clk);
        if(!dut.system_i.read_fault || done) $fatal(1,"read fault");
        reset_bus();
        inject_r=0; inject_b=1;
        submit();
        wait(error); @(negedge clk);
        if(!dut.system_i.write_fault || done) $fatal(1,"write fault");
        $display("V31_PASS overflow RRESP BRESP");
        $finish;
    end
    initial begin
        repeat(300000) @(posedge clk);
        $fatal(1,"timeout state=%d tile=%d",dut.system_i.state,dut.system_i.tile);
    end
endmodule
