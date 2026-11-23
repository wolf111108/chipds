// File: tb_v2_dequant.sv
// Author: wolf111108
// EN: Exercise integer-to-binary32 conversion at signed extremes and rounding ties.
// 中文：验证有符号极值、舍入中点及其两侧的二进制单精度反量化。
`timescale 1ns/1ps
`default_nettype none
module tb_v2_dequant;
    localparam N = `TB_FP_N;
    localparam TAG_W = $clog2(N);
    reg clk = 0;
    always #2.5 clk = ~clk;
    reg rst = 1, in_valid = 0;
    reg signed [31:0] in_acc = 0;
    reg signed [6:0] in_exp = 0;
    reg [TAG_W-1:0] in_tag = 0;
    wire out_valid;
    wire signed [31:0] out_acc;
    wire [31:0] out_fp32;
    wire [TAG_W-1:0] out_tag;
    v2_dequant #(.TAG_W(TAG_W)) dut (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .in_acc(in_acc),
        .in_exp(in_exp),
        .in_tag(in_tag),
        .out_valid(out_valid),
        .out_acc(out_acc),
        .out_fp32(out_fp32),
        .out_tag(out_tag)
    );

    reg [70:0] vectors[0:N-1]; // [exp7, raw32, IEEE binary32]
    integer received = 0;
    always @(posedge clk) begin
        if (!rst && out_valid) begin
            if (received >= N || out_tag !== TAG_W'(received) ||
                {out_acc, out_fp32} !== vectors[received][63:0])
                $fatal(1, "dequant vector %0d: tag=%0d ACC/FP=%h/%h expected %h",
                       received, out_tag, out_acc, out_fp32, vectors[received]);
            received = received + 1;
        end
    end

    integer i;
    initial begin
        $readmemh("dequant.mem", vectors);
        repeat (3) @(negedge clk);
        rst = 0;
        for (i = 0; i < N; i = i+1) begin
            if (i % 19 == 4) begin
                in_valid = 0;
                @(negedge clk);
            end
            in_valid = 1;
            {in_exp, in_acc} = vectors[i][70:32];
            in_tag = TAG_W'(i);
            @(negedge clk);
        end
        in_valid = 0;
        repeat (10) @(negedge clk);
        if (received != N) $fatal(1, "received %0d/%0d", received, N);
        $display("UNIT_PASS");
        $finish;
    end
endmodule
`default_nettype wire
