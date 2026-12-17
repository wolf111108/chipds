`timescale 1ns/1ps
module tb_v5;
    reg clk=0, rst=1, cmd_valid=0, cmd_skip=1;
    reg inject_r=0, inject_b=0, block_w=0;
    reg [31:0] cmd_w='hfc0, cmd_a='h800fc0, cmd_y=32'hffffffff;
    reg [4:0] cmd_qshift=2, cmd_vshift=4, cmd_shift=5;
    reg [3:0] cmd_mode=0;
    reg [2:0] cmd_m=1;
    reg [10:0] cmd_len;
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
    wire local_ready;
    reg [1279:0] local_data;
    reg local_valid=0;
    v5_system #(.LOCAL_IA(1)) dut(.*);
    axi_ddr_model ddr(.*);
    reg [31:0] held_ar;
    reg [7:0] held_arlen;
    reg stall_ar;
    always @(posedge clk) begin
        if ({awvalid,wvalid} !== 2'b00) $fatal(1,"DDR write request");
        if (!rst && stall_ar && (!arvalid || {araddr,arlen} !== held_ar))
            $fatal(1,"AR stability");
        stall_ar <= !rst && arvalid && !arready;
        {held_ar,held_arlen} <= {araddr,arlen};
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
    integer jobs, src, packfile, wb, ab, expect_first, pb, i, packs, accepts, reads, firsts;
    integer iafile, fill_cycles, fill_words, effective_m;
    integer metrics, tests=0, start_cycle, total, compute_cycles, pack_cycles, wait_cycles, issued;
    reg gemm_active, sm_active;
    wire executing = gemm_active || sm_active;
    string opname[0:9];
    // Count edges from accepted command up to (excluding) the done edge.
    // Test-only local fills never overlap compute or weight DMA.
    // Compute includes the interval until compute_done or sm_done. DMA
    // prefetch can overlap, so these counters are not additive.
    always @(posedge clk) begin
        if (rst) begin
            fill_cycles=0; fill_words=0;
            gemm_active=0; sm_active=0;
            compute_cycles=0; pack_cycles=0; wait_cycles=0; issued=0;
        end else begin
            if (local_ready) begin
                fill_cycles=fill_cycles+1;
                if (local_valid) fill_words=fill_words+1;
                if (arvalid || rvalid || dut.fetching || dut.pack_busy || executing)
                    $fatal(1,"excluded fill overlaps measured work");
            end
            if (arvalid && (araddr<cmd_w || araddr+(arlen+1)*64>cmd_w+wb*64))
                $fatal(1,"non-weight AXI read %h",araddr);
            if (dut.dma_awe || dut.dma_score_valid) $fatal(1,"IA over AXI");
            if (cmd_valid && cmd_ready) start_cycle=ddr.cycle;
            if (dut.core.compute_done) gemm_active=0;
            if (dut.sm_done) sm_active=0;
            if (dut.compute && dut.core_ready) gemm_active=1;
            if (dut.core.softmax_start) sm_active=1;
            if (gemm_active || sm_active) compute_cycles=compute_cycles+1;
            if (dut.dot && (dut.score_valid || dut.bypass_valid))
                $fatal(1,"fused QK requires internal score path");
            if (dut.pack_busy) pack_cycles=pack_cycles+1;
            if (dut.core.issue_valid) issued=issued+1;
            if (dut.state==dut.WAIT_A || (dut.state==dut.WAIT_W && dut.loaded<=dut.weight_id))
                wait_cycles=wait_cycles+1;
            if (dut.score_valid && !dut.core.rq_ready) $fatal(1,"score buffer not ready");
        end
    end

    reg [511:0] word;
    reg [1279:0] expect_window;
    integer expected_addr, probe;
    reg [1279:0] shadow[0:2047];
    reg [2047:0] touched;
    wire [1279:0] actual;
    // Verify the physical IA stripes after the last write, including data
    // which is no longer being consumed by a subsequent GEMM.
    for (genvar lane=0;lane<16;lane=lane+1) begin: readback
        assign actual[lane*80+:80] =
            dut.core.u_frontend.g_lane[lane].g_present.u_mm_tile_ram_act.memory[probe];
    end
    wire accept = dut.core.u_psum_accum_requant.accept;
    wire psread = dut.core.u_psum_accum_requant.psum_rd_en;
    wire first = dut.core.u_psum_accum_requant.cfg_first_accum;
    always @(posedge clk) begin
        if (rst) begin
            touched=0; packs=0; reads=0; firsts=0; accepts=0;
        end else begin
            if (ddr.cycle>2000000) $fatal(1,"timeout state=%d",dut.state);
            if (dut.pack_we) begin
                if (dut.ia_we || $fscanf(packfile,"%d %h",expected_addr,expect_window)!=2)
                    $fatal(1,"pack collision or EOF");
                if (dut.pack_addr!==expected_addr[10:0] || dut.pack_data!==expect_window)
                    $fatal(1,"window %d addr=%d expected=%d M=%d column_tile=%d weight=%d",
                           packs,dut.pack_addr,expected_addr,dut.m,dut.n,dut.weight_id);
                shadow[expected_addr]=expect_window;
                touched[expected_addr]=1;
                packs=packs+1;
            end
            if (psread !== (accept && !first)) $fatal(1,"Psum enable");
            if (accept) accepts=accepts+1;
            if (psread) reads=reads+1;
            if (accept && first) firsts=firsts+1;
        end
    end
    // Verify each physical window before another slab can overwrite it.
    integer committed;
    always @(negedge clk) begin
        local_valid=0;
        if (!rst && local_ready) begin
            if ($fscanf(iafile,"%h",local_data)!=1) $fatal(1,"IA EOF");
            local_valid=1;
        end
        if (rst) committed=0;
        else if (committed<packs) begin
            probe=expected_addr;
            #1ps;
            if (actual!==shadow[probe]) $fatal(1,"window not committed %d",probe);
            committed=committed+1;
        end
    end
    initial begin
        opname[0]="QK+Softmax"; opname[1]="Softmax"; opname[2]="Q"; opname[3]="K";
        opname[4]="O"; opname[5]="Gate"; opname[6]="Down"; opname[7]="V";
        opname[8]="Up"; opname[9]="PV";
        metrics=$fopen("metrics.csv","w");
        $fdisplay(metrics,"op,M,length,resident_cycles,latency_ns_at_5ns,compute_cycles,pack_cycles,weight_wait_cycles,issued,weight_kv_bytes,ddr_write_bytes,windows,psum_reads,first_reads_avoided,excluded_ia_fill_cycles");
        jobs=$fopen("jobs.txt","r");
        src=$fopen("weight.mem","r");
        iafile=$fopen("ia.mem","r");
        packfile=$fopen("pack.mem","r");
        repeat(2) @(negedge clk);
        while ($fscanf(jobs,"%d%d%d%d%d%d%d",cmd_mode,cmd_m,cmd_len,wb,ab,expect_first,pb)==7) begin
            reset_bus();
            for(i=0;i<wb;i=i+1) begin
                if ($fscanf(src,"%h",word)!=1) $fatal(1,"input EOF");
                ddr.mem[cmd_w/64+i]=word;
            end
            submit();
            while (!done && !error) @(negedge clk);
            if (error || ddr.reads!=wb || fill_words!=ab || committed!=pb || ddr.writes!=0 || ddr.wt!=0 ||
                packs!=pb || accepts!=reads+firsts || firsts!=expect_first)
                $fatal(1,"mode=%d read=%d write=%d packs=%d firsts=%d",cmd_mode,ddr.reads,ddr.writes,packs,firsts);
            tests=tests+1;
            total=ddr.cycle-start_cycle-fill_cycles;
            effective_m=cmd_m*((cmd_mode==0 || cmd_mode==1 || cmd_mode==9) ? 80 : 10);
            for(probe=0;probe<2048;probe=probe+1) if (touched[probe]) begin
                #1ps;
                if (actual!==shadow[probe]) $fatal(1,"A-SRAM mismatch at window %d",probe);
            end
            $fdisplay(metrics,"%s,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                opname[cmd_mode],effective_m,cmd_len,total,5*total,compute_cycles,pack_cycles,wait_cycles,
                issued,ddr.reads*64,ddr.writes*64,packs,reads,firsts,fill_cycles);
            $fflush(metrics);
            $display("PASS mode=%d M=%d len=%d cycles=%d reads=%d writes=%d windows=%d psum_reads=%d avoided=%d",
                cmd_mode,effective_m,cmd_len,total,ddr.reads,ddr.writes,packs,reads,firsts);
        end
        if (!tests) $fatal(1,"no tests");
        $fclose(metrics);
        $display("V5_PASS");
        $finish;
    end
endmodule
