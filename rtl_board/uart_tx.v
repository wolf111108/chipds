// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// Byte ready/valid input, held until accepted. 8N1 serial output idle high.
module uart_tx #(
    parameter integer CLKS_PER_BIT = 868
) (
    input wire clk,
    input wire rst,
    input wire [7:0] data,
    input wire data_valid,
    output wire data_ready,
    output wire tx
);
    localparam integer CW = $clog2(CLKS_PER_BIT+1);
    reg busy_q;
    reg [CW-1:0] timer_q;
    reg [3:0] bit_q;
    reg [9:0] shift_q;
    assign data_ready = !rst && !busy_q;
    assign tx = busy_q ? shift_q[0] : 1'b1;
    always @(posedge clk) begin
        if (rst) begin
            busy_q <= 0;
            timer_q <= 0;
            bit_q <= 0;
            shift_q <= 10'h3ff;
        end else begin
            if (!busy_q) begin
                if (data_valid) begin
                    shift_q <= {1'b1,data,1'b0};
                    busy_q <= 1;
                    timer_q <= CLKS_PER_BIT-1;
                    bit_q <= 0;
                end
            end else if (timer_q != 0) timer_q <= timer_q-1'b1;
            else begin
                timer_q <= CLKS_PER_BIT-1;
                shift_q <= {1'b1,shift_q[9:1]};
                if (bit_q == 9) busy_q <= 0;
                else bit_q <= bit_q+1'b1;
            end
        end
    end
`ifndef SYNTHESIS
    initial if (CLKS_PER_BIT < 4) $fatal(1,"uart_tx: CLKS_PER_BIT >= 4 required");
`endif
endmodule

`default_nettype wire
