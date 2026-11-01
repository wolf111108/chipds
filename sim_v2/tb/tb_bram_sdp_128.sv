// Portable contract test: public pins only, no hierarchical memory access.
`timescale 1ns/1ps
`include "config_v2.vh"
`ifndef TB_BRAM_DEPTH
`define TB_BRAM_DEPTH 17
`endif
module tb_bram_sdp_128;
    localparam integer DEPTH = `TB_BRAM_DEPTH;
    localparam integer AW = DEPTH > 1 ? $clog2(DEPTH) : 1;
    reg clk = 0;
    always #5 clk = ~clk;
    reg wr_en = 0, rd_en = 0;
    reg [AW-1:0] wr_addr = 0, rd_addr = 0;
    reg [127:0] wr_data = 0;
    reg [15:0] wr_strb = 0;
    wire [127:0] rd_data;
    bram_sdp_128 #(.DEPTH(DEPTH), .ADDR_W(AW), .USE_BRAM_IP(`V2_USE_BRAM_IP)) dut (
        .clk(clk), .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .wr_strb(wr_strb), .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data)
    );
    reg [7:0] oracle [0:DEPTH*16-1];
    reg [127:0] expected;
    bit expected_valid = 0;
    integer checks = 0, reads = 0, writes = 0, holds = 0;
    integer seed = 1, ignored, fault = 0;
    reg [31:0] random_state;
    function automatic [31:0] random_word;
        random_state = random_state ^ (random_state << 13);
        random_state = random_state ^ (random_state >> 17);
        random_state = random_state ^ (random_state << 5);
        return random_state;
    endfunction
    task automatic step;
        // All inputs are driven at the preceding falling edge.
        #1;
        if (expected_valid && rd_data !== expected)
            $fatal(1, "BRAM_MISMATCH asynchronous output change");
        @(posedge clk);
        if (rd_en) begin
            for (int b=0;b<16;b++) expected[8*b+:8]=oracle[16*int'(rd_addr)+b];
            expected_valid=1;
            reads++;
        end else holds++;
        if (wr_en) begin
            for (int b=0;b<16;b++) if (wr_strb[b]) oracle[16*int'(wr_addr)+b]=wr_data[8*b+:8];
            writes++;
        end
        #1;
        if (fault && expected_valid) begin expected[0]=~expected[0]; fault=0; end
        if (expected_valid) begin
            if (rd_data !== expected) $fatal(1,"BRAM_MISMATCH synchronous data/hold check=%0d",checks);
            checks++;
        end
        @(negedge clk);
    endtask
    initial begin
        ignored=$value$plusargs("SEED=%d",seed);
        ignored=$value$plusargs("FAULT_EXPECTED=%d",fault);
        random_state=32'(seed);
        @(negedge clk);
        // Initialize through writes; no assumed zero contents.
        for (int a=0;a<DEPTH;a++) begin
            wr_en=1;wr_addr=AW'(a);wr_strb=16'hffff;
            wr_data={random_word(),random_word(),random_word(),random_word()};step();
        end
        wr_en=0;rd_en=1;rd_addr=0;step();
        // Every byte mask, zero strobe and all-ones strobe at the last address.
        for (int b=0;b<18;b++) begin
            rd_en=0;wr_en=1;wr_addr=AW'(DEPTH-1);
            wr_strb=(b<16) ? (16'h1<<b) : (b==16 ? 16'h0 : 16'hffff);
            wr_data={random_word(),random_word(),random_word(),random_word()};step();
            wr_en=0;rd_en=1;rd_addr=AW'(DEPTH-1);step();
        end
        // Consecutive reads, random byte writes, read bubbles and independent ports.
        for (int n=0;n<2048;n++) begin
            rd_en=(random_word()%4)!=0;wr_en=(random_word()%3)!=0;
            rd_addr=AW'(random_word()%DEPTH);wr_addr=AW'(random_word()%DEPTH);
            if (wr_en && rd_en && wr_addr==rd_addr) wr_en=0;
            wr_strb=16'(random_word());
            wr_data={random_word(),random_word(),random_word(),random_word()};step();
        end
        wr_en=0;rd_en=1;
        for (int a=0;a<DEPTH;a++) begin rd_addr=AW'(a);step();end
        rd_en=0;repeat(5)step();
        if ($test$plusargs("COLLISION")) begin
            rd_en=1;wr_en=1;wr_addr=0;rd_addr=0;wr_strb=16'hffff;step();
            $fatal(1,"collision assertion did not fire");
        end
        if (checks<2000 || reads<1000 || holds<100 || writes<100)
            $fatal(1,"BRAM insufficient stimulus");
        $display("SIM_V2_BRAM_PASS depth=%0d checks=%0d reads=%0d writes=%0d holds=%0d",DEPTH,checks,reads,writes,holds);
        $finish;
    end
    initial begin #1000000; $fatal(1,"BRAM_TIMEOUT"); end
endmodule
