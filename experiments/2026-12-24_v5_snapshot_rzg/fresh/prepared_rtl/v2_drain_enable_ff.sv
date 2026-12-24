// Physical boundary for equivalent drain enables at distinct PE columns and
// converter lanes. Each preserved instance maps to one ordinary flip-flop.
`timescale 1ns/1ps
`default_nettype none
(* keep_hierarchy = "yes" *)
module v2_drain_enable_ff (
    input  wire clk,
    input  wire enable_d,
    output reg  enable_q
);
    always @(posedge clk)
        enable_q <= enable_d;
endmodule
`default_nettype wire
