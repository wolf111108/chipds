// File: tb_v2_pe.sv
// Author: wolf111108
// EN: Check packed W4 products, sparse issue bubbles, ACC reuse and registered readback.
// 中文：验证 W4 打包乘法、发射气泡、累加器复用和寄存读出。
`timescale 1ns/1ps
`default_nettype none
module tb_v2_pe #(parameter integer C = 35);
    // C=34 and 35 exercise both tail geometries and a second read group.
    localparam integer P = 2;
    reg clk = 0;
    always #2.5 clk = ~clk;
    reg rst = 1, acc_clear = 0, issue_valid = 0;
    reg [1:0] issue_plane = 0;
    reg [3*P-1:0] issue_digit = 0;
    reg [P-1:0] issue_sign = 0;
    reg [4*C-1:0] issue_weight = 0;
    reg read_row = 0;
    reg [$clog2(C)-1:0] read_col = 0;
    wire pipe_busy, retire;
    wire signed [31:0] read_sum;
    v2_pe_array #(.P(P), .C(C)) dut (
        .clk(clk),
        .rst(rst),
        .acc_clear(acc_clear),
        .issue_valid(issue_valid),
        .issue_plane(issue_plane),
        .issue_digit(issue_digit),
        .issue_sign(issue_sign),
        .issue_weight(issue_weight),
        .pipe_busy(pipe_busy),
        .retire(retire),
        .read_row(read_row),
        .read_col(read_col),
        .read_sum(read_sum)
    );

    integer accepted = 0, retired = 0;
    integer golden[0:P-1][0:C-1];
    reg [4:0] accepted_q = '0;
    always @(posedge clk) begin
        if (!rst && (retire !== accepted_q[4]))
            $fatal(1, "retire is misaligned with acceptance");
        if (!rst && (pipe_busy !== (issue_valid || (|accepted_q))))
            $fatal(1, "pipe_busy is misaligned with acceptance");
        accepted_q <= rst ? 5'b0 : {accepted_q[3:0], issue_valid};
        if (!rst && issue_valid) accepted = accepted + 1;
        if (!rst && retire) retired = retired + 1;
    end

    integer r, c, n, phase, w, digit, addr;
    initial begin
        // Vendor glbl holds GSR for 100 ns during device initialization.
        repeat (24) @(negedge clk);
        rst = 0;
        for (phase = 0; phase < 2; phase = phase+1) begin
            for (r = 0; r < P; r = r+1)
                for (c = 0; c < C; c = c+1)
                    golden[r][c] = 0;
            acc_clear = 1;
            @(negedge clk);
            acc_clear = 0;
            for (n = 0; n < 81; n = n+1) begin
                issue_valid = (n % 7 != 3);
                issue_plane = 2'(n+phase);
                for (c = 0; c < C; c = c+1)
                    issue_weight[4*c +: 4] = 4'(n*5+3*c+phase);
                for (r = 0; r < P; r = r+1) begin
                    issue_sign[r] = 1'((n+r+phase)/3);
                    digit = (n+r+phase)%5;
                    issue_digit[3*r +: 3] = 3'(digit);
                    for (c = 0; c < C; c = c+1) begin
                        w = $signed(issue_weight[4*c +: 4]);
                        if (issue_valid)
                            golden[r][c] = golden[r][c] +
                                (issue_sign[r] ? -digit : digit) * w * (1 << (2*issue_plane));
                    end
                end
                @(negedge clk);
            end
            issue_valid = 0;
            while (pipe_busy) @(negedge clk);
            if (accepted != retired) $fatal(1, "retired=%0d accepted=%0d", retired, accepted);
            // Alternate rows while advancing columns. Check one result every edge.
            for (addr = 0; addr <= P*C; addr = addr+1) begin
                if (addr < P*C) begin
                    read_row = 1'(addr % P);
                    read_col = $clog2(C)'(addr / P);
                end
                @(negedge clk);
                if (addr > 0) begin
                    r = (addr-1) % P;
                    c = (addr-1) / P;
                    if (read_sum !== golden[r][c])
                        $fatal(1, "phase %0d [%0d,%0d]: got %0d expected %0d",
                               phase, r, c, read_sum, golden[r][c]);
                end
            end
        end
        $display("PE_RESULT p=%0d c=%0d issued=%0d retired=%0d sums=%0d", P, C, accepted, retired, 2*P*C);
        $display("UNIT_PASS");
        $finish;
    end
    initial begin
        repeat (2000) @(posedge clk);
        $fatal(1, "PE timeout");
    end
endmodule
`default_nettype wire
