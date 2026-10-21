`timescale 1ns/1ps

module tb_dsp_packing;
    parameter integer USE_DSP48E1 = 0;
    reg clk = 0;
    reg rst = 1, ce = 0, clear = 0, in_valid = 0, in_last = 0;
    reg [4:0] in_shift = 0;
    reg [1:0] bg0 = 0, bg1 = 0;
    reg sign0 = 0, sign1 = 0, last_bg = 0, weight_int4 = 0;
    reg signed [7:0] weight0 = 0, weight1 = 0;
    reg signed [24:0] a = 0;
    reg signed [17:0] b = 0;
    wire raw_valid, packed_valid, commit_valid, done;
    wire signed [47:0] raw_p;
    wire signed [10:0] p00, p01, p10, p11;
    wire signed [31:0] acc00, acc01, acc10, acc11;

    dsp48e1_mul #(.USE_DSP48E1(USE_DSP48E1)) raw_dut (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .a(a), .b(b), .out_valid(raw_valid), .p(raw_p)
    );
    bg_dsp_pack_2x2 #(.USE_DSP48E1(USE_DSP48E1)) packed_dut (
        .clk(clk), .rst(rst | clear), .ce(ce), .in_valid(in_valid),
        .bg0(bg0), .bg1(bg1), .sign0(sign0), .sign1(sign1),
        .last_bg(last_bg), .weight_int4(weight_int4),
        .weight0(weight0), .weight1(weight1), .out_valid(packed_valid),
        .product00(p00), .product01(p01), .product10(p10), .product11(p11)
    );
    bg_dsp_mac_2x2 #(.USE_DSP48E1(USE_DSP48E1)) mac_dut (
        .clk(clk), .rst(rst), .ce(ce), .clear(clear),
        .in_valid(in_valid), .in_last(in_last), .in_shift(in_shift),
        .bg0(bg0), .bg1(bg1), .sign0(sign0), .sign1(sign1),
        .last_bg(last_bg), .weight_int4(weight_int4),
        .weight0(weight0), .weight1(weight1),
        .commit_valid(commit_valid), .done(done),
        .acc00(acc00), .acc01(acc01), .acc10(acc10), .acc11(acc11)
    );

    // Independent scalar arithmetic oracle: no packing/extraction formulas.
    reg signed [63:0] raw_ref [0:2];
    reg [2:0] raw_v;
    integer prod_ref [0:2][0:3];
    integer shift_ref [0:2];
    reg [2:0] prod_v, last_ref;
    reg signed [31:0] sum_ref [0:3];
    reg commit_ref, done_ref;
    integer d0, d1, c0, c1, w0, w1, i, j;
    reg signed [63:0] a64, b64, got64;
    integer steps = 0, product_checks = 0, commits = 0, dones = 0;

    task step;
        begin
            commit_ref = 0;
            done_ref = 0;
            if (rst | clear) begin
                prod_v = 0;
                last_ref = 0;
                for (j = 0; j < 4; j = j + 1) sum_ref[j] = 0;
                for (i = 0; i < 3; i = i + 1) begin
                    shift_ref[i] = 0;
                    for (j = 0; j < 4; j = j + 1) prod_ref[i][j] = 0;
                end
            end else if (ce) begin
                // Retire the pre-edge product, before advancing the oracle.
                if (prod_v[2]) begin
                    for (j = 0; j < 4; j = j + 1)
                        sum_ref[j] = sum_ref[j] + (prod_ref[2][j] <<< shift_ref[2]);
                    commit_ref = 1;
                    done_ref = last_ref[2];
                end
                for (i = 2; i > 0; i = i - 1) begin
                    shift_ref[i] = shift_ref[i-1];
                    for (j = 0; j < 4; j = j + 1) prod_ref[i][j] = prod_ref[i-1][j];
                end
                prod_v = {prod_v[1:0], in_valid};
                last_ref = {last_ref[1:0], in_last};
                shift_ref[0] = in_shift;
                d0 = bg0 + (sign0 && last_bg);
                d1 = bg1 + (sign1 && last_bg);
                c0 = sign0 ? -d0 : d0;
                c1 = sign1 ? -d1 : d1;
                w0 = weight_int4 ? $signed(weight0[3:0]) : $signed(weight0);
                w1 = weight_int4 ? $signed(weight1[3:0]) : $signed(weight1);
                prod_ref[0][0] = c0*w0;
                prod_ref[0][1] = c0*w1;
                prod_ref[0][2] = c1*w0;
                prod_ref[0][3] = c1*w1;
            end

            if (rst) begin
                raw_v = 0;
                for (i = 0; i < 3; i = i + 1) raw_ref[i] = 0;
            end else if (ce) begin
                raw_ref[2] = raw_ref[1];
                raw_ref[1] = raw_ref[0];
                a64 = a;
                b64 = b;
                raw_ref[0] = a64*b64;
                raw_v = {raw_v[1:0], in_valid};
            end

            #4 clk = 1;
            #1;
            steps = steps + 1;
            got64 = raw_p;
            if (raw_valid !== raw_v[2] || got64 !== raw_ref[2])
                $fatal(1, "raw multiply/latency mismatch step=%0d got=%0d expected=%0d valid=%b/%b", steps, got64, raw_ref[2], raw_valid, raw_v[2]);
            if (packed_valid !== prod_v[2])
                $fatal(1, "packed valid mismatch step=%0d", steps);
            if (packed_valid) begin
                if ($signed(p00) !== prod_ref[2][0] || $signed(p01) !== prod_ref[2][1] ||
                    $signed(p10) !== prod_ref[2][2] || $signed(p11) !== prod_ref[2][3])
                    $fatal(1, "packing mismatch step=%0d got=[%0d,%0d,%0d,%0d] expected=[%0d,%0d,%0d,%0d]", steps,
                        p00,p01,p10,p11,prod_ref[2][0],prod_ref[2][1],prod_ref[2][2],prod_ref[2][3]);
                product_checks = product_checks + 1;
            end
            if (acc00 !== sum_ref[0] || acc01 !== sum_ref[1] || acc10 !== sum_ref[2] || acc11 !== sum_ref[3])
                $fatal(1, "accumulation mismatch step=%0d", steps);
            if (commit_valid !== commit_ref || done !== done_ref)
                $fatal(1, "commit/done mismatch step=%0d", steps);
            if (commit_valid) commits = commits + 1;
            if (done) dones = dones + 1;
            #5 clk = 0;
        end
    endtask

    task random_sample;
        begin
            a = $urandom;
            b = $urandom;
            bg0 = $urandom;
            bg1 = $urandom;
            sign0 = $urandom;
            sign1 = $urandom;
            last_bg = $urandom;
            weight_int4 = $urandom;
            weight0 = $urandom;
            weight1 = $urandom;
            in_shift = ($urandom % 4)*2;
            in_last = (($urandom % 19) == 0);
            in_valid = (($urandom % 5) != 0);
        end
    endtask

    integer n, u, v, combo, corner, seed = 32'h1b5c709;
    integer job, k, g, aa0, aa1, ww0, ww1, raw0, raw1;
    integer dense [0:3];
    integer done_before;
    integer a_edge [0:6];
    integer b_edge [0:6];
    initial begin
        n = $urandom(seed);
        // Also outlast UNISIM glbl's startup GSR when testing that backend.
        repeat (20) step;
        rst = 0;
        ce = 1;
        in_valid = 1;
        a_edge[0] = -16777216; a_edge[1] = -16777215; a_edge[2] = -1;
        a_edge[3] = 0; a_edge[4] = 1; a_edge[5] = 16777214; a_edge[6] = 16777215;
        b_edge[0] = -131072; b_edge[1] = -131071; b_edge[2] = -1;
        b_edge[3] = 0; b_edge[4] = 1; b_edge[5] = 131070; b_edge[6] = 131071;
        for (u = 0; u < 7; u = u + 1)
            for (v = 0; v < 7; v = v + 1) begin
                a = a_edge[u]; b = b_edge[v]; step;
            end

        // Complete INT4 input space: 16 BG pairs * 4 signs * 2 last_bg
        // values * 256 weight pairs = 32768 accepted packets.
        weight_int4 = 1;
        in_shift = 0;
        in_last = 0;
        for (combo = 0; combo < 128; combo = combo + 1) begin
            bg0 = combo[1:0]; bg1 = combo[3:2];
            sign0 = combo[4]; sign1 = combo[5]; last_bg = combo[6];
            for (u = 0; u < 16; u = u + 1)
                for (v = 0; v < 16; v = v + 1) begin
                    weight0 = 8'ha0 | u; // Deliberately non-sign-extended upper bits.
                    weight1 = 8'h50 | v;
                    step;
                end
        end

        // All 65536 INT8 weight pairs for five BG/sign boundary patterns.
        weight_int4 = 0;
        for (corner = 0; corner < 5; corner = corner + 1) begin
            last_bg = 1;
            case (corner)
                0: begin bg0=3; bg1=3; sign0=0; sign1=0; end // 3,3
                1: begin bg0=3; bg1=3; sign0=1; sign1=1; end // -4,-4
                2: begin bg0=0; bg1=3; sign0=0; sign1=1; end // 0,-4
                3: begin bg0=3; bg1=0; sign0=1; sign1=0; end // -4,0
                4: begin bg0=1; bg1=3; sign0=1; sign1=0; end // -2,3
            endcase
            for (u = -128; u < 128; u = u + 1)
                for (v = -128; v < 128; v = v + 1) begin
                    weight0 = u; weight1 = v; step;
                end
        end

        // Deliberately overflow the 32-bit accumulator; the contract is wrap,
        // not saturation. A single widened product still fits (512 << 21).
        clear = 1; ce = 0; step;
        clear = 0; ce = 1; in_valid = 1; in_shift = 21;
        bg0 = 3; bg1 = 3; sign0 = 1; sign1 = 1; last_bg = 1;
        weight_int4 = 0; weight0 = -128; weight1 = -128;
        repeat (5) step;
        in_valid = 0;
        repeat (4) step;

        // Bubbles, global stalls, mode changes, signed port extremes, and
        // reset/clear while work is in flight (including ce=0).
        for (n = 0; n < 12000; n = n + 1) begin
            random_sample;
            ce = (($urandom % 4) != 0);
            rst = ((n % 397) == 0);
            clear = ((n % 211) == 0);
            step;
        end
        rst = 0; clear = 0;

        // Full 2x16 @ 16x2 integer GEMM, with BG reconstruction and exact
        // shared-zero skipping. Compare final sums directly to dense A*W.
        for (job = 0; job < 32; job = job + 1) begin
            clear = 1; ce = 0; in_valid = 0; step;
            clear = 0;
            weight_int4 = job[0];
            for (j = 0; j < 4; j = j + 1) dense[j] = 0;
            done_before = dones;
            for (k = 0; k < 16; k = k + 1) begin
                aa0 = $signed($urandom % 256) - 128;
                aa1 = $signed($urandom % 256) - 128;
                if (k == 15) aa0 = -1; // Last lowest BG is guaranteed valid.
                if (weight_int4) begin
                    ww0 = $signed($urandom % 16) - 8;
                    ww1 = $signed($urandom % 16) - 8;
                end else begin
                    ww0 = $signed($urandom % 256) - 128;
                    ww1 = $signed($urandom % 256) - 128;
                end
                dense[0] = dense[0] + aa0*ww0;
                dense[1] = dense[1] + aa0*ww1;
                dense[2] = dense[2] + aa1*ww0;
                dense[3] = dense[3] + aa1*ww1;
                for (g = 3; g >= 0; g = g - 1) begin
                    sign0 = aa0 < 0; sign1 = aa1 < 0;
                    raw0 = (aa0 >> (2*g)) & 3;
                    raw1 = (aa1 >> (2*g)) & 3;
                    bg0 = sign0 ? (raw0 ^ 3) : raw0;
                    bg1 = sign1 ? (raw1 ^ 3) : raw1;
                    last_bg = g == 0;
                    in_shift = 2*g;
                    weight0 = ww0; weight1 = ww1;
                    in_last = (k == 15 && g == 0);
                    in_valid = ((bg0 + (sign0 && last_bg)) != 0) ||
                               ((bg1 + (sign1 && last_bg)) != 0);
                    if (($urandom % 3) == 0) begin ce = 0; step; end
                    ce = 1; step;
                end
            end
            in_valid = 0; in_last = 0; ce = 1;
            repeat (4) step;
            if (acc00 !== dense[0] || acc01 !== dense[1] || acc10 !== dense[2] || acc11 !== dense[3])
                $fatal(1, "dense GEMM mismatch job=%0d", job);
            if (dones != done_before + 1)
                $fatal(1, "GEMM completion count mismatch job=%0d", job);
        end
        $display("PASS backend=%0d cycles=%0d packed_checks=%0d commits=%0d dense_jobs=32", USE_DSP48E1, steps, product_checks, commits);
        $finish;
    end
    initial begin
        #100000000;
        $fatal(1, "timeout");
    end
endmodule
