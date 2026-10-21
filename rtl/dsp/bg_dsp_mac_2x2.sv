`timescale 1ns/1ps
`default_nettype none

// Four independent accumulators around one packed DSP multiply.
// in_shift is the mathematical bit weight (e.g. 2*BG_index), not a latency.
// in_last marks the last transaction of a sum; last_bg marks the lowest BG.
// clear aborts pending work and clears all sums, even with ce=0.
// commit_valid/done are one-clock events; product pipeline valid holds on ce=0.
module bg_dsp_mac_2x2 #(
    parameter integer USE_DSP48E1 = 0,
    parameter integer ACC_WIDTH = 32
) (
    input  wire                         clk,
    input  wire                         rst,
    input  wire                         ce,
    input  wire                         clear,
    input  wire                         in_valid,
    input  wire                         in_last,
    input  wire [4:0]                   in_shift,
    input  wire [1:0]                   bg0,
    input  wire [1:0]                   bg1,
    input  wire                         sign0,
    input  wire                         sign1,
    input  wire                         last_bg,
    input  wire                         weight_int4,
    input  wire signed [7:0]            weight0,
    input  wire signed [7:0]            weight1,
    output reg                          commit_valid,
    output reg                          done,
    output reg signed [ACC_WIDTH-1:0]   acc00,
    output reg signed [ACC_WIDTH-1:0]   acc01,
    output reg signed [ACC_WIDTH-1:0]   acc10,
    output reg signed [ACC_WIDTH-1:0]   acc11
);
    wire flush = rst | clear;
    wire product_valid;
    wire signed [10:0] p00, p01, p10, p11;
    bg_dsp_pack_2x2 #(.USE_DSP48E1(USE_DSP48E1)) packed_mul (
        .clk(clk), .rst(flush), .ce(ce), .in_valid(in_valid),
        .bg0(bg0), .bg1(bg1), .sign0(sign0), .sign1(sign1),
        .last_bg(last_bg), .weight_int4(weight_int4),
        .weight0(weight0), .weight1(weight1), .out_valid(product_valid),
        .product00(p00), .product01(p01), .product10(p10), .product11(p11)
    );

    reg [4:0] shift_q [0:2];
    reg [2:0] last_q;
    integer stage;
    always @(posedge clk) begin
        if (flush) begin
            last_q <= 3'b0;
            for (stage = 0; stage < 3; stage = stage + 1)
                shift_q[stage] <= 5'd0;
        end else if (ce) begin
            last_q <= {last_q[1:0], in_last};
            shift_q[0] <= in_shift;
            for (stage = 1; stage < 3; stage = stage + 1)
                shift_q[stage] <= shift_q[stage-1];
        end
    end

    // Extend BEFORE shifting. Accumulation is signed, wrapping arithmetic.
    wire signed [ACC_WIDTH-1:0] e00 = {{(ACC_WIDTH-11){p00[10]}}, p00};
    wire signed [ACC_WIDTH-1:0] e01 = {{(ACC_WIDTH-11){p01[10]}}, p01};
    wire signed [ACC_WIDTH-1:0] e10 = {{(ACC_WIDTH-11){p10[10]}}, p10};
    wire signed [ACC_WIDTH-1:0] e11 = {{(ACC_WIDTH-11){p11[10]}}, p11};

    always @(posedge clk) begin
        if (flush) begin
            acc00 <= '0;
            acc01 <= '0;
            acc10 <= '0;
            acc11 <= '0;
            commit_valid <= 1'b0;
            done <= 1'b0;
        end else begin
            commit_valid <= 1'b0;
            done <= 1'b0;
            if (ce && product_valid) begin
                acc00 <= acc00 + (e00 <<< shift_q[2]);
                acc01 <= acc01 + (e01 <<< shift_q[2]);
                acc10 <= acc10 + (e10 <<< shift_q[2]);
                acc11 <= acc11 + (e11 <<< shift_q[2]);
                commit_valid <= 1'b1;
                done <= last_q[2];
            end
        end
    end

    // synthesis translate_off
    initial begin
        if (ACC_WIDTH < 11)
            $fatal(1, "ACC_WIDTH must be at least 11");
    end
    always @(posedge clk) begin
        if (!flush && ce && in_valid && in_shift > ACC_WIDTH-11)
            $fatal(1, "in_shift can overflow a single widened product");
    end
    // synthesis translate_on
endmodule

`default_nettype wire
