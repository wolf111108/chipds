// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// 8N1, LSB first. CLKS_PER_BIT >= 4. data_valid/error are single-cycle
// events; downstream must always accept a completed byte. No parity/CTS.
module uart_rx #(
    parameter integer CLKS_PER_BIT = 868
) (
    input wire clk,
    input wire rst,
    input wire rx,
    output reg [7:0] data,
    output reg data_valid,
    output reg frame_error
);
    localparam integer CW = $clog2(CLKS_PER_BIT+1);
    localparam [1:0] S_IDLE=0, S_START=1, S_DATA=2, S_STOP=3;
    (* ASYNC_REG="TRUE" *) reg [1:0] rx_sync;
    reg [1:0] rx_cs;
    reg [CW-1:0] timer_q;
    reg [2:0] bit_q;
    reg [7:0] shift_q;
    always @(posedge clk) begin
        if (rst) begin
            rx_sync <= 2'b11;
            rx_cs <= S_IDLE;
            timer_q <= 0;
            bit_q <= 0;
            shift_q <= 0;
            data <= 0;
            data_valid <= 0;
            frame_error <= 0;
        end else begin
            rx_sync <= {rx_sync[0], rx};
            data_valid <= 0;
            frame_error <= 0;
            case (rx_cs)
                S_IDLE: if (!rx_sync[1]) begin
                    timer_q <= CLKS_PER_BIT/2-1;
                    rx_cs <= S_START;
                end
                S_START: if (timer_q != 0) timer_q <= timer_q-1'b1;
                else if (!rx_sync[1]) begin
                    timer_q <= CLKS_PER_BIT-1;
                    bit_q <= 0;
                    rx_cs <= S_DATA;
                end else rx_cs <= S_IDLE;
                S_DATA: if (timer_q != 0) timer_q <= timer_q-1'b1;
                else begin
                    shift_q[bit_q] <= rx_sync[1];
                    timer_q <= CLKS_PER_BIT-1;
                    if (bit_q == 7) rx_cs <= S_STOP;
                    else bit_q <= bit_q+1'b1;
                end
                S_STOP: if (timer_q != 0) timer_q <= timer_q-1'b1;
                else begin
                    data <= shift_q;
                    data_valid <= rx_sync[1];
                    frame_error <= !rx_sync[1];
                    rx_cs <= S_IDLE;
                end
                default: rx_cs <= S_IDLE;
            endcase
        end
    end
`ifndef SYNTHESIS
    initial if (CLKS_PER_BIT < 4) $fatal(1,"uart_rx: CLKS_PER_BIT >= 4 required");
`endif
endmodule

`default_nettype wire
