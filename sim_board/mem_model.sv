// Simulation-only memory with deterministic stalls, byte strobes, sticky
// responses, error injection and reset cancellation. No DDR PHY timing model.
`timescale 1ns/1ps
module mem_model #(
    parameter integer BYTES=1048576
) (
    input wire clk,rst,
    input wire req_valid,
    output wire req_ready,
    input wire req_write,
    input wire [31:0] req_addr,
    input wire [127:0] req_wdata,
    input wire [15:0] req_wstrb,
    output reg rsp_valid,
    input wire rsp_ready,
    output reg [127:0] rsp_data,
    output reg rsp_error,
    input wire fault_enable,
    input wire [31:0] fault_addr
);
    reg [7:0] mem[0:BYTES-1];
    reg pending;
    reg [4:0] delay_q;
    reg [31:0] rng=1;
    integer seed=1,unused;
    initial begin
        unused=$value$plusargs("SEED=%d",seed);
        rng=32'(seed==0?1:seed);
        for(integer i=0;i<BYTES;i=i+1) mem[i]=8'ha5;
    end
    assign req_ready=!rst && !pending && !rsp_valid && rng[1:0]!=0;
    always @(posedge clk) begin
        rng<={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
        if(rst) begin pending<=0;rsp_valid<=0;delay_q<=0;rsp_data<=0;rsp_error<=0;end
        else begin
            if(rsp_valid && rsp_ready) rsp_valid<=0;
            if(req_valid && req_ready) begin
                pending<=1;
                delay_q<={1'b0,rng[7:4]}+1'b1;
                rsp_error<=req_addr[3:0]!=0 || req_addr>=BYTES || (fault_enable && req_addr==fault_addr);
                rsp_data<=0;
                if(req_addr[3:0]==0 && req_addr<BYTES && !(fault_enable && req_addr==fault_addr)) begin
                    for(integer b=0;b<16;b=b+1) begin
                        if(req_write && req_wstrb[b]) mem[req_addr+b]<=req_wdata[8*b +: 8];
                        if(!req_write) rsp_data[8*b +: 8]<=mem[req_addr+b];
                    end
                end
            end
            if(pending) begin
                if(delay_q==0) begin pending<=0;rsp_valid<=1;end
                else delay_q<=delay_q-1'b1;
            end
        end
    end
endmodule
