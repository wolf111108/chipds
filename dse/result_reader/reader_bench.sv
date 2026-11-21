// OOC only. Register the two frozen input buses so the data side of the
// readout has physical launch flops. The stimulus holds them during EMIT.
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"
module reader_bench (
    input wire clk, rst, start, emit_enable, qin_ready,
    input wire [`V2_CMD_W-1:0] context_i,
    input wire [`V2_P*`V2_C*32-1:0] sum_tile,
    input wire [`V2_C*64-1:0] qtable,
    output wire qin_valid, reader_empty,
    output wire [`V2_QIN_W-1:0] qin_payload
);
    reg [`V2_P*`V2_C*32-1:0] sums_q;
    reg [`V2_C*64-1:0] params_q;
    always @(posedge clk) begin
        sums_q <= sum_tile;
        params_q <= qtable;
    end
    result_reader u_result_reader (.sum_tile(sums_q), .qtable(params_q), .*);
endmodule
`default_nettype wire
