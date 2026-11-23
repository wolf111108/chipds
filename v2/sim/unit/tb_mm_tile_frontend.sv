// =====================================================================
// File / 文件: tb_mm_tile_frontend.sv
// Author: wolf111108 | Contact / 联系: github.com/wolf111108/chipds/issues
// Revision / 版本: 1.0 | Date / 日期: 2026-11-23
// EN: Check all signed A8 values, W/plane/sign/digit alignment, sparse
//     and dense issue timing, opposite-bank writes and reset cancellation.
// CN: 穷举覆盖 A8 数值，逐拍核对 W、位组、符号和数字；验证稠密与
//     稀疏周期数、乒乓写入和复位中断。P/C/K_MAX 为正整数。
// Use / 运行: bash v2/sim/unit/run_frontend.sh
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module tb_mm_tile_frontend #(
    parameter integer P = 3,
    parameter integer C = 5,
    parameter integer K_MAX = 33
);
    localparam integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1;
    localparam integer TEST_COUNT = 260;
    reg clk = 1'b0;
    reg rst = 1'b1;
    reg act_we = 1'b0;
    reg act_bank;
    reg [K_AW-1:0] act_addr;
    reg [8*P-1:0] act_data;
    reg weight_we = 1'b0;
    reg weight_bank;
    reg [K_AW-1:0] weight_addr;
    reg [4*C-1:0] weight_data;
    reg start = 1'b0;
    reg run_bank;
    reg [K_AW-1:0] k_last;
    reg skip_enable;
    wire issue_valid;
    wire [3*P-1:0] issue_digit;
    wire [P-1:0] issue_sign;
    wire [1:0] issue_plane;
    wire [4*C-1:0] issue_weight;
    wire frontend_done;

    reg [4*C-1:0] expected_weight [0:4*K_MAX-1];
    reg [1:0] expected_plane [0:4*K_MAX-1];
    reg [P-1:0] expected_sign [0:4*K_MAX-1];
    reg [3*P-1:0] expected_digit [0:4*K_MAX-1];
    reg [255:0] covered_a8 = 256'b0;
    integer expected_count;
    integer expected_slots;
    integer total_issues = 0;
    integer case_id;
    integer length;
    integer kind;
    integer k;

    always #5 clk = !clk;

    mm_tile_frontend #(
        .P(P),
        .C(C),
        .K_MAX(K_MAX)
    ) u_mm_tile_frontend (
        .clk(clk),
        .rst(rst),
        .act_we(act_we),
        .act_bank(act_bank),
        .act_addr(act_addr),
        .act_data(act_data),
        .weight_we(weight_we),
        .weight_bank(weight_bank),
        .weight_addr(weight_addr),
        .weight_data(weight_data),
        .start(start),
        .run_bank(run_bank),
        .k_last(k_last),
        .skip_enable(skip_enable),
        .issue_valid(issue_valid),
        .issue_digit(issue_digit),
        .issue_sign(issue_sign),
        .issue_plane(issue_plane),
        .issue_weight(issue_weight),
        .frontend_done(frontend_done)
    );

    // Fixed integer stimuli: zero, small signed values, full-range sweep.
    function automatic integer make_a(input integer seed, addr, token, pattern);
        case (pattern)
            0: make_a = 0;
            1: make_a = (17*token + 11*addr + seed) % 4 - 2;
            default: make_a = ((37*seed + addr*P + token) % 256) - 128;
        endcase
    endfunction

    function automatic [4*C-1:0] make_weights(input integer seed, addr);
        integer col;
        integer value;
        begin
            for (col=0; col<C; col=col+1) begin
                value = (seed + 5*addr + 3*col) % 16;
                make_weights[4*col +: 4] = value[3:0];
            end
        end
    endfunction

    // Separate A and W addresses deliberately. Normal tile loads write W
    // back-to-front while writing A front-to-back.
    task automatic drive_writes(input bit bank,
                                input integer a_addr, w_addr, seed, pattern);
        integer token;
        integer value;
        begin
            act_we = 1'b1;
            weight_we = 1'b1;
            act_bank = bank;
            weight_bank = bank;
            act_addr = K_AW'(a_addr);
            weight_addr = K_AW'(w_addr);
            weight_data = make_weights(seed, w_addr);
            for (token=0; token<P; token=token+1) begin
                value = make_a(seed, a_addr, token, pattern);
                act_data[8*token +: 8] = value[7:0];
            end
        end
    endtask

    // Build the oracle from signed integers. For a negative a, the
    // uncorrected magnitude is -a-1; restore one in the least digit.
    task automatic make_expected(input integer seed, extent, pattern,
                                 input bit skip);
        integer addr, plane, token, value, magnitude, digit, kept_for_k;
        reg [P-1:0] signs;
        reg [3*P-1:0] digits;
        begin
            expected_count = 0;
            expected_slots = 0;
            for (addr=0; addr<extent; addr=addr+1) begin
                kept_for_k = 0;
                for (plane=0; plane<4; plane=plane+1) begin
                    for (token=0; token<P; token=token+1) begin
                        value = make_a(seed, addr, token, pattern);
                        covered_a8[value+128] = 1'b1;
                        signs[token] = value < 0;
                        magnitude = (value < 0) ? -value-1 : value;
                        digit = (magnitude / (1 << (2*plane))) % 4;
                        if ((plane == 0) && (value < 0))
                            digit = digit + 1;
                        digits[3*token +: 3] = digit[2:0];
                    end
                    if ((|digits) || !skip) begin
                        expected_sign[expected_count] = signs;
                        expected_digit[expected_count] = digits;
                        expected_plane[expected_count] = plane[1:0];
                        expected_weight[expected_count] = make_weights(seed, addr);
                        expected_count = expected_count + 1;
                        kept_for_k = kept_for_k + 1;
                    end
                end
                expected_slots = expected_slots + ((kept_for_k == 0) ? 1 : kept_for_k);
            end
        end
    endtask

    // Called on a negedge. Change the external controls after the
    // acceptance edge to check that compute configuration was sampled.
    task automatic launch(input bit bank, input integer extent, input bit skip);
        begin
            act_we = 1'b0;
            weight_we = 1'b0;
            start = 1'b1;
            run_bank = bank;
            k_last = K_AW'(extent-1);
            skip_enable = skip;
            @(negedge clk);
            start = 1'b0;
            run_bank = !bank;
            k_last = '0;
            skip_enable = !skip;
        end
    endtask

    task automatic check_active_tile(input integer seed, input bit bank);
        integer issued, elapsed, write_k;
        begin
            issued = 0;
            elapsed = 0;
            write_k = 0;
            while ((frontend_done !== 1'b1) && (elapsed <= 4*K_MAX+8)) begin
                if (issue_valid === 1'b1) begin
                    if ((issued >= expected_count) ||
                        (issue_sign !== expected_sign[issued]) ||
                        (issue_digit !== expected_digit[issued]) ||
                        (issue_plane !== expected_plane[issued]) ||
                        (issue_weight !== expected_weight[issued]))
                        $fatal(1, "payload mismatch case=%0d issue=%0d", seed, issued);
                    issued = issued + 1;
                end
                if ((issue_valid === 1'bx) || (frontend_done === 1'bx))
                    $fatal(1, "unknown control case=%0d cycle=%0d", seed, elapsed);
                drive_writes(!bank, write_k, write_k, seed+15, 2);
                write_k = (write_k+1) % K_MAX;
                @(negedge clk);
                elapsed = elapsed + 1;
            end
            if ((frontend_done !== 1'b1) || (issue_valid !== 1'b0) ||
                (issued != expected_count) || (elapsed != expected_slots+2))
                $fatal(1, "completion case=%0d issues=%0d/%0d elapsed=%0d expected=%0d",
                       seed, issued, expected_count, elapsed, expected_slots+2);
            total_issues = total_issues + issued;
            act_we = 1'b0;
            weight_we = 1'b0;
            @(negedge clk);
            if ((frontend_done !== 1'b0) || (issue_valid !== 1'b0))
                $fatal(1, "unexpected extra event case=%0d", seed);
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;
        // Interrupt the pipeline after issue is presented. Reuse the
        // initialized bank after reset; its pre-reset contents must persist.
        drive_writes(1'b0, 0, 0, 17, 2);
        @(negedge clk);
        launch(1'b0, 1, 1'b0);
        repeat (2) @(negedge clk);
        if (issue_valid !== 1'b1)
            $fatal(1, "reset scenario never reached issue");
        rst = 1'b1;
        @(negedge clk);
        rst = 1'b0;
        repeat (6) begin
            if ((frontend_done !== 1'b0) || (issue_valid !== 1'b0))
                $fatal(1, "stale issue/completion after reset");
            @(negedge clk);
        end
        make_expected(17, 1, 2, 1'b1);
        launch(1'b0, 1, 1'b1);
        check_active_tile(17, 1'b0);

        for (case_id=0; case_id<TEST_COUNT; case_id=case_id+1) begin
            length = 1 + (case_id*5) % K_MAX;
            kind = (case_id < 5) ? ((case_id/2) % 2) : 2;
            make_expected(case_id, length, kind, case_id[0]);
            for (k=0; k<length; k=k+1) begin
                drive_writes(case_id[0], k, length-1-k, case_id, kind);
                @(negedge clk);
            end
            launch(case_id[0], length, case_id[0]);
            check_active_tile(case_id, case_id[0]);
        end
        if (covered_a8 !== {256{1'b1}})
            $fatal(1, "incomplete A8 sweep");
        $display("FRONTEND_PASS P=%0d C=%0d K_MAX=%0d completed=%0d issues=%0d A8_values=256",
                 P, C, K_MAX, TEST_COUNT+1, total_issues);
        $finish;
    end
endmodule

`default_nettype wire
