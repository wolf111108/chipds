// One program from RUN through HALT. One response cycle for external 128-bit reads/writes.
`timescale 1ns/1ps
`include "config_v2.vh"
`define G dut.u_bsc_accel_v2
module tb_npu_w4;
    localparam P=`V2_P, C=`V2_C, K=`PROFILE_K, N=P*C;
    reg clk=0, rst=1, run_valid=0;
    always #2.5 clk=~clk;
    wire ready, done, imem_en, mem_valid, mem_write;
    wire [31:0] error_code, retired, imem_addr, addr;
    wire [127:0] wdata;
    wire [15:0] strb;
    wire rsp_ready;
    reg iv=0, rv=0;
    reg [127:0] idata=0, rdata=0;
    reg [127:0] imem[0:35]; // 7 LOAD, 1 GEMM, 1 HALT
    reg [127:0] mem[0:`PROFILE_WORDS-1];
    reg [7:0] golden[0:N-1];
    reg [31:0] sums[0:N-1];
    reg keep[0:4*K-1], seen[0:4*K-1];
    npu_core dut (.clk(clk),.rst(rst),.run_valid(run_valid),.run_ready(ready),
        .start_pc(32'b0),.busy(),.done(done),.error_code(error_code),.pc(),.retired(retired),
        .imem_en(imem_en),.imem_addr(imem_addr),.imem_valid(iv),.imem_data(idata),
        .imem_initialized(1'b1),.mem_valid(mem_valid),.mem_ready(!rv),.mem_write(mem_write),
        .mem_addr(addr),.mem_wdata(wdata),.mem_wstrb(strb),.mem_rsp_valid(rv),
        .mem_rsp_ready(rsp_ready),.mem_rdata(rdata),.mem_error(1'b0));
    always @(posedge clk) begin
        iv <= imem_en;
        if (imem_en) idata <= imem[imem_addr>>4];
        if (rv && rsp_ready) rv <= 0;
        if (mem_valid && !rv) begin
            if ((addr>>4)>=`PROFILE_WORDS || |addr[3:0]) $fatal(1,"bad memory address");
            rv <= 1;
            if (!mem_write) rdata <= mem[addr>>4];
            else for (integer i=0;i<16;i=i+1)
                if (strb[i]) mem[addr>>4][8*i +: 8] <= wdata[8*i +: 8];
        end
    end

    integer cycle=0, state_cycles[0:19], load_cycles[0:3];
    integer first_edge[0:10], last_edge[0:10], events[0:10];
    integer index_gk, weight_count=0, result_count=0, skip_count=-1;
    reg measuring=0;
    task mark(input integer index);
        begin
            if (!events[index]) first_edge[index]=cycle;
            last_edge[index]=cycle;
            events[index]=events[index]+1;
        end
    endtask
    always @(posedge clk) if (measuring) begin
        state_cycles[dut.npu_cs]=state_cycles[dut.npu_cs]+1;
        if (dut.npu_cs>=4 && dut.npu_cs<=7)
            load_cycles[dut.region_q]=load_cycles[dut.region_q]+1;
        if (dut.g_cmd_valid && dut.g_cmd_ready) mark(0);
        if (`G.act_req_valid && `G.act_req_ready) mark(1);
        if (`G.act_rsp_valid && `G.act_rsp_ready) mark(2);
        if (`G.desc_valid && `G.desc_ready) mark(3);
        if (`G.w_req_valid && `G.w_req_ready) begin
            mark(4);
            index_gk=`G.w_req_payload[36:34]*K+`G.w_req_payload[46:37];
            if (index_gk>=4*K || seen[index_gk] || (`PROFILE_SKIP && !keep[index_gk]))
                $fatal(1,"incorrect weight request for group %d",index_gk);
            seen[index_gk]=1;
            weight_count=weight_count+1;
        end
        if (`G.w_rsp_valid && `G.w_rsp_ready) mark(5);
        if (`G.mac_valid && `G.mac_ready) mark(6);
        if (`G.mac_retire_valid) mark(7);
        if (`G.qin_valid && `G.qin_ready) begin
            mark(8);
            if (`G.qin_acc !== sums[result_count]) $fatal(1,"ACC32 mismatch %d",result_count);
            result_count=result_count+1;
        end
        if (dut.g_out_valid && dut.g_out_ready) mark(9);
        if (dut.g_status_valid && dut.g_status_ready) begin
            mark(10);
            skip_count=dut.g_status[183:152];
        end
        cycle=cycle+1;
        if (cycle>2000000) $fatal(1,"timeout");
    end
    initial begin
        $readmemh("instructions.mem",imem);
        $readmemh("memory.mem",mem);
        $readmemh("golden.mem",golden);
        $readmemh("sums.mem",sums);
        $readmemh("keep.mem",keep);
        for (integer i=0;i<4*K;i=i+1) seen[i]=0;
        for (integer i=0;i<20;i=i+1) state_cycles[i]=0;
        for (integer i=0;i<4;i=i+1) load_cycles[i]=0;
        for (integer i=0;i<11;i=i+1) begin
            first_edge[i]=-1; last_edge[i]=-1; events[i]=0;
        end
        repeat(4) @(negedge clk);
        rst=0; run_valid=1; measuring=1;
        @(posedge clk);
        if (ready !== 1'b1 || dut.child_rst !== 1'b0)
            $fatal(1,"RUN must be accepted before clearing the children");
        @(negedge clk);
        run_valid=0;
        @(posedge clk);
        if (dut.child_rst !== 1'b1 || imem_en !== 1'b1 || imem_addr !== 32'd0)
            $fatal(1,"RUN clear must coincide with the first instruction read");
        @(posedge clk);
        if (dut.child_rst !== 1'b0)
            $fatal(1,"RUN clear lasted more than one cycle");
        wait(done);
        @(negedge clk);
        measuring=0;
        if (error_code !== 0 || retired !== 8 || result_count!=N || events[9]!=N ||
            skip_count!=(`PROFILE_SKIP ? 2*K : 0) || weight_count!=4*K-skip_count ||
            events[5]!=weight_count || events[6]!=weight_count || events[7]!=weight_count)
            $fatal(1,"completion/count mismatch");
        for (integer i=0;i<N;i=i+1)
            if (mem[(`PROFILE_DEST+i)/16][8*(i%16) +: 8] !== golden[i])
                $fatal(1,"output mismatch %d",i);
        for (integer i=0;i<20;i=i+1) $display("STATE %0d %0d",i,state_cycles[i]);
        for (integer i=0;i<4;i=i+1) $display("LOAD %0d %0d",i,load_cycles[i]);
        for (integer i=0;i<11;i=i+1)
            $display("EVENT %0d %0d %0d %0d",i,events[i],first_edge[i],last_edge[i]);
        $display("W4_PASS cycles=%0d zero_groups=%0d skipped=%0d weights=%0d outputs=%0d",
                 cycle,2*K,skip_count,weight_count,N);
        $finish;
    end
endmodule
