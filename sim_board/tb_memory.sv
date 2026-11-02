`timescale 1ns/1ps
module tb_memory;
    reg clk=0;always #5 clk=~clk;
    reg rst=1,valid=0,write_req=0,rsp_ready=0,fault=0;
    reg [31:0] addr=0;
    reg [127:0] data=0;
    reg [15:0] strb=0;
    wire ready,rsp_valid,error;
    wire [127:0] result;
    reg [7:0] oracle[0:1023];
    reg [31:0] rng=1;
    integer seed=1,unused,count=0;
    memory_env #(.AXI(1),.BYTES(1024)) memory (
        .clk(clk),.rst(rst),.req_valid(valid),.req_ready(ready),.req_write(write_req),
        .req_addr(addr),.req_wdata(data),.req_wstrb(strb),.rsp_valid(rsp_valid),
        .rsp_ready(rsp_ready),.rsp_data(result),.rsp_error(error),.fault_enable(fault),.fault_addr(32'd960)
    );
    function automatic [31:0] rand32;
        rng=rng^(rng<<13);rng=rng^(rng>>17);rng=rng^(rng<<5);return rng;
    endfunction
    task automatic transact(input bit wr,input integer address,input reg[127:0] payload,input reg[15:0] mask,input bit expected_error);
        integer t;
        reg[127:0] expected;
        @(negedge clk);write_req=wr;addr=32'(address);data=payload;strb=mask;valid=1;t=0;
        do begin @(posedge clk);t=t+1;if(t>100)$fatal(1,"MEM_REQ_TIMEOUT");end while(!ready);
        @(negedge clk);valid=0;
        if(!expected_error && address<1024)begin
            for(integer b=0;b<16;b=b+1)begin
                if(wr && mask[b])oracle[address+b]=payload[8*b +:8];
                expected[8*b +:8]=oracle[address+b];
            end
        end
        t=0;while(!rsp_valid)begin @(negedge clk);t=t+1;if(t>100)$fatal(1,"MEM_RSP_TIMEOUT");end
        repeat(rand32()%13+1)@(negedge clk);
        if(error!==expected_error || (!wr && !expected_error && result!==expected))
            $fatal(1,"MEM_MISMATCH address=%h got=%h expected=%h err=%b/%b",addr,result,expected,error,expected_error);
        rsp_ready=1;@(negedge clk);rsp_ready=0;count=count+1;
    endtask
    initial begin
        unused=$value$plusargs("SEED=%d",seed);rng=32'(seed==0?1:seed);
        for(integer i=0;i<1024;i=i+1)oracle[i]=8'ha5;
        repeat(5)@(negedge clk);rst=0;
        for(integer i=0;i<200;i=i+1)begin
            integer address;
            address=(rand32()%64)*16;
            transact(1,address,{rand32(),rand32(),rand32(),rand32()},16'(rand32()),0);
            transact(0,address,0,0,0);
        end
        transact(0,1024,0,0,1);
        transact(0,3,0,0,1);
        fault=1;transact(0,960,0,0,1);transact(1,960,'1,'1,1);fault=0;
        // Reset immediately after the private request is accepted, before AXI AW/W.
        @(negedge clk);valid=1;write_req=1;addr=0;data=0;strb=0;
        do @(posedge clk);while(!ready);
        @(negedge clk);valid=0;rst=1;repeat(3)@(negedge clk);rst=0;
        repeat(50)begin @(negedge clk);if(rsp_valid)$fatal(1,"MEM_RESET phantom response");end
        transact(1,0,'1,'1,0);transact(0,0,0,0,0);
        if(memory.cancelled!=1 || memory.outstanding!=0)$fatal(1,"MEM_RESET accounting");
        $display("MEMORY_PASS transactions=%0d reset_cancel=%0d",count,memory.cancelled);$finish;
    end
    initial begin #2000000;$fatal(1,"MEM_GLOBAL_TIMEOUT");end
endmodule
