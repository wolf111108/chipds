// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// All logic operates in the supplied core/UI clock domain. UART RX is
// synchronized by uart_rx. CLK_HZ must match the actual supplied clock.
module board_uart_top #(
    parameter integer CLK_HZ=100000000,
    parameter integer BAUD=115200,
    parameter integer MEM_BYTES=1048576,
    parameter integer USE_DIV_IP=0
) (
    input wire clk,
    input wire rst,
    input wire calibrated,
    input wire uart_rxd,
    output wire uart_txd,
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
    localparam integer DIVISOR=(CLK_HZ+BAUD/2)/BAUD;
    wire [7:0] rx_data,tx_data;
    wire rx_valid,rx_error,rx_ready_unused,tx_valid,tx_ready;
    uart_rx #(.CLKS_PER_BIT(DIVISOR)) u_uart_rx (
        .clk(clk),.rst(rst),.rx(uart_rxd),.data(rx_data),.data_valid(rx_valid),.frame_error(rx_error)
    );
    uart_tx #(.CLKS_PER_BIT(DIVISOR)) u_uart_tx (
        .clk(clk),.rst(rst),.data(tx_data),.data_valid(tx_valid),.data_ready(tx_ready),.tx(uart_txd)
    );
    board_byte_top #(.MEM_BYTES(MEM_BYTES),.USE_DIV_IP(USE_DIV_IP),.GAP_CYCLES(CLK_HZ)) u_board_byte_top (
        .clk(clk),.rst(rst),.calibrated(calibrated),.rx_data(rx_data),.rx_valid(rx_valid),
        .rx_error(rx_error),.rx_ready(rx_ready_unused),.tx_data(tx_data),.tx_valid(tx_valid),.tx_ready(tx_ready),
        .mem_valid(mem_valid),.mem_ready(mem_ready),.mem_write(mem_write),.mem_addr(mem_addr),
        .mem_wdata(mem_wdata),.mem_wstrb(mem_wstrb),.mem_rsp_valid(mem_rsp_valid),
        .mem_rsp_ready(mem_rsp_ready),.mem_rdata(mem_rdata),.mem_error(mem_error),
        .npu_busy(npu_busy),.npu_done(npu_done),.npu_error(npu_error)
    );
endmodule

`default_nettype wire
