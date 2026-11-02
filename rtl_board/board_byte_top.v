// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// Byte-stream top for fast functional verification. board_uart_top adds PHY.
module board_byte_top #(
    parameter integer MEM_BYTES=1048576,
    parameter integer USE_DIV_IP=0,
    parameter integer GAP_CYCLES=100000000
) (
    input wire clk,
    input wire rst,
    input wire calibrated,
    input wire [7:0] rx_data,
    input wire rx_valid,
    input wire rx_error,
    output wire rx_ready,
    output wire [7:0] tx_data,
    output wire tx_valid,
    input wire tx_ready,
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
    wire req_valid,req_ready,rsp_valid,rsp_ready;
    wire [223:0] req_body;
    wire [15:0] rsp_code,rsp_aux;
    wire [127:0] rsp_data;
    uart_packet #(.GAP_CYCLES(GAP_CYCLES)) u_uart_packet (
        .clk(clk),.rst(rst),.rx_data(rx_data),.rx_valid(rx_valid),.rx_error(rx_error),
        .rx_ready(rx_ready),.tx_data(tx_data),.tx_valid(tx_valid),.tx_ready(tx_ready),
        .req_valid(req_valid),.req_ready(req_ready),.req_body(req_body),
        .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_code(rsp_code),.rsp_data(rsp_data),.rsp_aux(rsp_aux)
    );
    board_platform #(.MEM_BYTES(MEM_BYTES),.USE_DIV_IP(USE_DIV_IP)) u_board_platform (
        .clk(clk),.rst(rst),.calibrated(calibrated),.req_valid(req_valid),.req_ready(req_ready),
        .req_body(req_body),.rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_code(rsp_code),
        .rsp_data(rsp_data),.rsp_aux(rsp_aux),.mem_valid(mem_valid),.mem_ready(mem_ready),
        .mem_write(mem_write),.mem_addr(mem_addr),.mem_wdata(mem_wdata),.mem_wstrb(mem_wstrb),
        .mem_rsp_valid(mem_rsp_valid),.mem_rsp_ready(mem_rsp_ready),.mem_rdata(mem_rdata),
        .mem_error(mem_error),.npu_busy(npu_busy),.npu_done(npu_done),.npu_error(npu_error)
    );
endmodule

`default_nettype wire
