// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

`include "config_v2.vh"
// UART command execution, instruction BRAM, NPU and locked memory mux.
// Host DDR/IMEM accesses and RUN are serialized. While NPU busy only
// PING/STATUS are accepted; memory ownership cannot change in flight.
// Calibrated must remain asserted for a run; loss requires platform reset.
module board_platform #(
    parameter integer IMEM_WORDS=256,
    parameter integer MEM_BYTES=1048576,
    parameter integer USE_DIV_IP=0
) (
    input wire clk,
    input wire rst,
    input wire calibrated,
    input wire req_valid,
    output wire req_ready,
    input wire [223:0] req_body,
    output wire rsp_valid,
    input wire rsp_ready,
    output reg [15:0] rsp_code,
    output reg [127:0] rsp_data,
    output reg [15:0] rsp_aux,
    output wire mem_valid,
    input wire mem_ready,
    output wire mem_write,
    output wire [31:0] mem_addr,
    output wire [127:0] mem_wdata,
    output wire [15:0] mem_wstrb,
    input wire mem_rsp_valid,
    output wire mem_rsp_ready,
    input wire [127:0] mem_rdata,
    input wire mem_error,
    output wire npu_busy,
    output wire npu_done,
    output wire [31:0] npu_error
);
    localparam [2:0] S_IDLE=0,S_REPLY=1,S_MEM=2,S_MEM_WAIT=3,S_RUN=4,S_IMEM=5;
    reg [2:0] host_cs;
    reg [31:0] addr_q;
    reg [127:0] data_q;
    reg [15:0] strb_q;
    reg write_q;
    wire [7:0] op=req_body[15:8];
    wire [31:0] addr=req_body[79:48];
    wire [127:0] data=req_body[207:80];
    wire [15:0] aux=req_body[223:208];
    wire run_valid=!rst && host_cs==S_RUN;
    wire run_ready;
    wire [31:0] npu_pc,npu_retired;
    wire imem_en,imem_valid,imem_initialized;
    wire [31:0] imem_addr;
    wire [127:0] imem_data;
    wire imem_write=!rst && host_cs==S_IMEM;
    wire n_valid,n_ready,n_write,n_rsp_valid,n_rsp_ready;
    wire [31:0] n_addr;
    wire [127:0] n_wdata;
    wire [15:0] n_wstrb;
    assign req_ready=!rst && host_cs==S_IDLE;
    assign rsp_valid=!rst && host_cs==S_REPLY;
    assign mem_valid=!rst && calibrated && (npu_busy ? n_valid : host_cs==S_MEM);
    assign mem_write=npu_busy ? n_write:write_q;
    assign mem_addr=npu_busy ? n_addr:addr_q;
    assign mem_wdata=npu_busy ? n_wdata:data_q;
    assign mem_wstrb=npu_busy ? n_wstrb:strb_q;
    assign mem_rsp_ready=!rst && (npu_busy ? n_rsp_ready : host_cs==S_MEM_WAIT);
    assign n_ready=mem_ready && calibrated && npu_busy;
    assign n_rsp_valid=mem_rsp_valid && npu_busy;
    instruction_bram #(.WORDS(IMEM_WORDS)) u_instruction_bram (
        .clk(clk),.rst(rst),.wr_en(imem_write),.wr_addr(addr_q),.wr_data(data_q),
        .rd_en(imem_en),.rd_addr(imem_addr),.rd_valid(imem_valid),
        .rd_data(imem_data),.rd_initialized(imem_initialized)
    );
    npu_core #(.IMEM_WORDS(IMEM_WORDS),.MEM_BYTES(MEM_BYTES),.USE_DIV_IP(USE_DIV_IP)) u_npu_core (
        .clk(clk),.rst(rst),.run_valid(run_valid),.run_ready(run_ready),.start_pc(addr_q),
        .busy(npu_busy),.done(npu_done),.error_code(npu_error),.pc(npu_pc),.retired(npu_retired),
        .imem_en(imem_en),.imem_addr(imem_addr),.imem_valid(imem_valid),
        .imem_data(imem_data),.imem_initialized(imem_initialized),
        .mem_valid(n_valid),.mem_ready(n_ready),.mem_write(n_write),.mem_addr(n_addr),
        .mem_wdata(n_wdata),.mem_wstrb(n_wstrb),.mem_rsp_valid(n_rsp_valid),
        .mem_rsp_ready(n_rsp_ready),.mem_rdata(mem_rdata),.mem_error(mem_error)
    );
    always @(posedge clk) begin
        if(rst) begin
            host_cs<=S_IDLE;
            addr_q<=0;
            data_q<=0;
            strb_q<=0;
            write_q<=0;
            rsp_code<=0;
            rsp_data<=0;
            rsp_aux<=0;
        end else begin
            case(host_cs)
                S_IDLE: if(req_valid) begin
                    addr_q<=addr;
                    data_q<=data;
                    strb_q<=aux;
                    write_q<=op==2;
                    rsp_code<=0;
                    rsp_data<=0;
                    rsp_aux<=0;
                    host_cs<=S_REPLY;
                    if(req_body[7:0]!=1 || req_body[47:32]!=0) rsp_code<=1;
                    else case(op)
                        1: rsp_data<={32'd512,16'(`V2_C),16'(`V2_P),32'd1,32'h3155504e};
                        6: rsp_data<={npu_retired,npu_pc,npu_error,29'd0,calibrated,npu_done,npu_busy};
                        2,3: begin
                            if(npu_busy) rsp_code<=4;
                            else if(!calibrated) rsp_code<=5;
                            else if(addr[3:0]!=0 || addr>=MEM_BYTES) rsp_code<=3;
                            else host_cs<=S_MEM;
                        end
                        4: begin
                            if(npu_busy) rsp_code<=4;
                            else if(addr[3:0]!=0 || addr>=IMEM_WORDS*16 || aux!=16'hffff) rsp_code<=3;
                            else host_cs<=S_IMEM;
                        end
                        5: begin
                            if(npu_busy) rsp_code<=4;
                            else if(!calibrated) rsp_code<=5;
                            else if(addr[5:0]!=0 || addr>=IMEM_WORDS*16) rsp_code<=3;
                            else host_cs<=S_RUN;
                        end
                        default: rsp_code<=2;
                    endcase
                end
                S_IMEM: host_cs<=S_REPLY;
                S_RUN: if(run_ready) host_cs<=S_REPLY;
                S_MEM: if(mem_ready && calibrated) host_cs<=S_MEM_WAIT;
                S_MEM_WAIT: if(mem_rsp_valid) begin
                    rsp_code<=mem_error ? 16'd6:16'd0;
                    rsp_data<=write_q ? 128'd0:mem_rdata;
                    host_cs<=S_REPLY;
                end
                S_REPLY: if(rsp_ready) host_cs<=S_IDLE;
                default: host_cs<=S_IDLE;
            endcase
        end
    end
`ifndef SYNTHESIS
    always @(posedge clk) if(!rst && npu_busy && !calibrated)
        $fatal(1,"board_platform: calibration lost; reset platform and memory together");
`endif
endmodule

`default_nettype wire
