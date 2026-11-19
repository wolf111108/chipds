`timescale 1ns/1ps
module tb_w4_lowpower;
    reg clk = 0;
    always #2 clk = ~clk;
    reg rst, ce, in_valid;
    reg [23:0] d;
    reg [7:0] token_sign;
    reg [1023:0] w;
    reg [255:0] w_signed;
    wire [14335:0] a, b, c;
    wire va, vb, vc;
    bg4_a8c256_r2c3        baseline (.products(a), .out_valid(va), .*);
    bg4_a8c256_r2c3_g      gated    (.products(b), .out_valid(vb), .*);
    bg4_a8c256_r2c3_g_hold held     (.products(c), .out_valid(vc), .*);

    reg [14335:0] expected [0:3];
    reg [3:0] valid;
    reg [1023:0] last_w;
    reg [255:0] last_signed;
    integer cycle, k, r, signed_weight, digit;
    parameter integer TRACE_SAMPLES = 4096;
    reg [1055:0] trace_words [0:TRACE_SAMPLES+63];
    string trace_path;
    integer use_trace, cycles;
    initial begin
        use_trace = $value$plusargs("TRACE=%s", trace_path);
        cycles = use_trace ? TRACE_SAMPLES + 68 : 113;
        if (use_trace) $readmemh(trace_path, trace_words);
        for (cycle = 0; cycle < cycles; cycle = cycle + 1) begin
            @(negedge clk);
            rst = cycle == 0 || cycle == 37 || cycle == 74;
            ce = cycle % 9 != 2 && cycle % 9 != 3 && cycle != 37;
            in_valid = cycle % 7 != 1;
            for (r = 0; r < 8; r = r + 1)
                d[3*r +: 3] = (cycle % 6 < 3) ? 0 : $urandom_range(4, 0);
            token_sign = $urandom;
            for (k = 0; k < 32; k = k + 1)
                w[k*32 +: 32] = $urandom;
            for (k = 0; k < 8; k = k + 1)
                w_signed[k*32 +: 32] = $urandom;
            if (cycle % 11 == 0) w = 0;
            if (use_trace) begin
                rst = cycle < 32;
                ce = 1;
                in_valid = cycle < TRACE_SAMPLES + 64;
                w_signed = '1;
                if (in_valid) begin
                    {w,token_sign,d} = trace_words[cycle];
                    if (^{w,token_sign,d} === 1'bx) $fatal(1, "missing trace word %0d", cycle);
                end else begin
                    d = 0;
                end
            end
            #1;
            if (cycle > 0) begin
                if (held.broadcast_w !== ((ce && (|d)) ? w : last_w) ||
                    held.broadcast_signed !== ((ce && (|d)) ? w_signed : last_signed))
                    $fatal(1, "weight isolation at cycle %0d", cycle);
            end
            @(posedge clk);
            if (rst) begin
                valid = 0;
                for (k = 0; k < 4; k = k + 1) expected[k] = 0;
                last_w = 0;
                last_signed = 0;
            end else if (ce) begin
                valid = {valid[2:0], in_valid};
                for (k = 3; k > 0; k = k - 1) expected[k] = expected[k-1];
                for (k = 0; k < 256; k = k + 1) begin
                    signed_weight = w[4*k +: 4];
                    if (w_signed[k] && w[4*k+3]) signed_weight = signed_weight - 16;
                    for (r = 0; r < 8; r = r + 1) begin
                        digit = d[3*r +: 3];
                        if (token_sign[r]) digit = -digit;
                        expected[0][7*(256*r+k) +: 7] = digit * signed_weight;
                    end
                end
                if (|d) begin
                    last_w = w;
                    last_signed = w_signed;
                end
            end
            #1;
            if ({va,vb,vc} !== {3{valid[3]}} ||
                a !== expected[3] || b !== expected[3] || c !== expected[3])
                $fatal(1, "product or valid mismatch at cycle %0d", cycle);
        end
        $display("PASS: three W4 arrays, %0d cycles, all 2048 lanes", cycles);
        $finish;
    end
endmodule
