module tb_system;
    reg clk=0, rst=1, cmd_qk, cmd_skip;
    reg inject_r=0, inject_b=0, block_w=0;
    reg [31:0] cmd_w='hfc0, cmd_a='h40fc0, cmd_y='h80fc0;
    reg [9:0] cmd_k;
    reg [4:0] cmd_chunks, cmd_shift=6;
    reg [7:0] cmd_groups, cmd_reuse;
    reg [10:0] cmd_len=1018;
    reg cmd_valid=0;
    wire cmd_ready, busy, done, error;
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
    v41_system dut(.*);
    axi_ddr_model ddr(.*);
    // Compare the unquantized V4 snapshot at each accepted L64 beat.
    // Only the six reference jobs consume vectors, not restarts or fault tests.
    integer planes, plane_beats, expected_beats;
    reg check_planes=0;
    reg [767:0] expected_plane;
    always @(posedge clk) begin
        if (check_planes && dut.core.drain_out_valid &&
                            dut.core.drain_out_ready) begin
            if ($fscanf(planes,"%h",expected_plane)!=1) $fatal(1,"plane EOF");
            if (dut.core.drain_out_plane_vec !== expected_plane ||
                dut.core.drain_out_row !== 9-plane_beats%10 ||
                dut.core.drain_out_group !== (plane_beats/10)%4)
                $fatal(1,"ACC12 case=%0d beat=%0d",n,plane_beats);
            plane_beats=plane_beats+1;
        end
    end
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
        #1; // Allow combinational cmd_ready to settle before submit.
    endtask
    task automatic submit;
        if (cmd_ready!==1) $fatal(1,"not ready");
        cmd_valid=1;
        @(negedge clk);
        cmd_valid=0;
    endtask
    // Fill a complete V4 weight half. Row 2047 and 4095 alias if bit 11
    // is dropped, and row 2048 exercises the first word of the next page.
    task automatic page_boundary;
        integer row, first, byte_addr, b;
        reg [511:0] w;
        reset_bus();
        cmd_k=512; cmd_chunks=8; cmd_groups=1; cmd_reuse=1;
        cmd_qk=0; cmd_skip=1; cmd_shift=6;
        cmd_w='hfc0; cmd_a='h88fc0; cmd_y='hc0fc0;
        for(b=0;b<640;b=b+1) ddr.mem[cmd_a/64+b]=0;
        for(row=0;row<4096;row=row+1) begin
            case(row)
                2047: w={128{4'd1}};
                2048: w={128{4'd2}};
                4095: w={128{4'd4}};
                default: w=0;
            endcase
            first=cmd_w/64+2*row;
            ddr.mem[first]=w;
            ddr.mem[first+1]=w;
            if (w!=0) for(b=0;b<10;b=b+1) begin
                byte_addr=cmd_a+row*10+b;
                ddr.mem[byte_addr/64][(byte_addr%64)*8+:8]=8'd64;
            end
        end
        submit();
        while (!done && !error) @(negedge clk);
        if (error || ddr.reads!=8192+640 || ddr.writes!=40 || ddr.bh!=ddr.wt)
            $fatal(1,"4096-row transfer");
        // All outputs are (1+2+4)*64 >> 6, including across K chunks.
        for(b=0;b<40;b=b+1)
            if (ddr.mem[cmd_y/64+b]!=={64{8'd7}}) $fatal(1,"page data beat=%0d",b);
        $display("PASS V4 W rows=4096 probes=2047/2048/4095 R=%0d W=%0d",ddr.reads,ddr.writes);
    endtask
    initial begin
        jobs=$fopen("jobs.txt","r");
        src=$fopen("input.mem","r");
        gold=$fopen("gold.mem","r");
        planes=$fopen("planes.mem","r");
        n=0;
        repeat(2) @(negedge clk);
        reset_bus();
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
            plane_beats=0;
            expected_beats=cmd_groups*cmd_reuse*(cmd_qk?4:1)*cmd_chunks*4*40;
            check_planes=1;
            submit();
            while (!done && !error) begin
                @(negedge clk);
                if(ddr.cycle>8500) block_w=0;
            end
            check_planes=0;
            if(error || ddr.early_count!=1 || ddr.reads!=wb+ab || ddr.writes!=yb || ddr.bh!=ddr.wt)
                $fatal(1,"completion case %d state=%d read=%d/%d write=%d/%d",n,dut.state,ddr.reads,wb+ab,ddr.writes,yb);
            if (plane_beats!=expected_beats) $fatal(1,"incomplete plane stream");
            $display("PASS ACC12 case=%0d checked=%0d",n,plane_beats*64);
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
                @(negedge clk); // SUCCESS returns to IDLE.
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
        if (!cmd_ready || busy || done || error || ddr.rt || ddr.wt) $fatal(1,"reset while loading");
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
        if(!dut.read_fault || done) $fatal(1,"read fault");
        reset_bus();
        inject_r=0; inject_b=1;
        submit();
        wait(error); @(negedge clk);
        if(!dut.write_fault || done) $fatal(1,"write fault");
        inject_b=0;
        page_boundary();
        $display("V41_PASS overflow RRESP BRESP");
        $finish;
    end
    initial begin
        repeat(300000) @(posedge clk);
        $fatal(1,"timeout state=%d tile=%d",dut.state,dut.tile);
    end
endmodule
