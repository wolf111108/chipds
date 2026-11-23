// =====================================================================
// File / 文件: tb_mm_tile_frontend.sv
// Author: wolf111108 | Contact / 联系: github.com/wolf111108/chipds/issues
// Revision / 版本: 2.0 | Date / 日期: 2026-11-23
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
    reg [1:0] digit_plane;
    reg skip_enable;
    wire issue_valid;
    wire [3*P-1:0] issue_digit;
    wire [P-1:0] issue_sign;
    wire [1:0] issue_plane;
    wire [4*C-1:0] issue_weight;
    wire frontend_done;

    reg [K_AW-1:0] expected_addr [0:K_MAX-1];
    reg [P-1:0] expected_sign [0:K_MAX-1];
    reg [3*P-1:0] expected_digit [0:K_MAX-1];
    reg [255:0] covered_a8 [0:3];
    integer expected_count;
    integer expected_slots;
    integer total_issues = 0;
    integer completed = 0;

    // Sample the actual weight RAM pins at the active edge. The PE sees
    // the registered weight and issue controls on the following half-cycle.
    reg sampled_read;
    reg sampled_bank;
    reg [K_AW-1:0] sampled_addr;
    always @(posedge clk) begin
        sampled_read <= u_mm_tile_frontend.u_mm_tile_ram_weight.rd_en;
        sampled_bank <= u_mm_tile_frontend.u_mm_tile_ram_weight.rd_bank;
        sampled_addr <= u_mm_tile_frontend.u_mm_tile_ram_weight.rd_addr;
    end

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
        .digit_plane(digit_plane),
        .skip_enable(skip_enable),
        .issue_valid(issue_valid),
        .issue_digit(issue_digit),
        .issue_sign(issue_sign),
        .issue_plane(issue_plane),
        .issue_weight(issue_weight),
        .frontend_done(frontend_done)
    );

    // Include completely empty windows, adjacent survivors across a window
    // boundary, a nonzero final partial window, and isolated token activity.
    function automatic integer make_a(input integer seed, addr, token, pattern);
        case (pattern)
            0: make_a = 0;
            1: make_a = (17*token + 11*addr + seed) % 4 - 2;
            2: make_a = ((37*seed + addr*P + token) % 256) - 128;
            default: begin
                make_a = 0;
                if ((token == addr % P) && (addr == 0 || addr == 15 ||
                    addr == 16 || addr >= 64)) begin
                    case (addr % 4)
                        0: make_a = -128;
                        1: make_a = -4;
                        2: make_a = -1;
                        3: make_a = 127;
                    endcase
                end
            end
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
    // front-to-back while writing A back-to-front.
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
                                 input bit skip, input integer plane);
        integer addr, token, value, magnitude, digit, kept_in_window;
        reg [P-1:0] signs;
        reg [3*P-1:0] digits;
        begin
            expected_count = 0;
            expected_slots = 0;
            kept_in_window = 0;
            for (addr=0; addr<extent; addr=addr+1) begin
                for (token=0; token<P; token=token+1) begin
                    value = make_a(seed, addr, token, pattern);
                    covered_a8[plane][value+128] = 1'b1;
                    signs[token] = value < 0;
                    magnitude = (value < 0) ? -value-1 : value;
                    digit = (magnitude / (1 << (2*plane))) % 4;
                    if ((plane == 0) && (value < 0))
                        digit = digit + 1;
                    digits[3*token +: 3] = digit[2:0];
                end
                if ((|digits) || !skip) begin
                    expected_addr[expected_count] = K_AW'(addr);
                    expected_sign[expected_count] = signs;
                    expected_digit[expected_count] = digits;
                    expected_count = expected_count + 1;
                    kept_in_window = kept_in_window + 1;
                end
                if ((addr % 16 == 15) || (addr == extent-1)) begin
                    expected_slots = expected_slots + ((kept_in_window == 0) ? 1 : kept_in_window);
                    kept_in_window = 0;
                end
            end
        end
    endtask

    // Change every command field after acceptance to test its capture.
    task automatic launch(input bit bank, input integer extent,
                          input bit skip, input integer plane);
        begin
            act_we = 1'b0;
            weight_we = 1'b0;
            start = 1'b1;
            run_bank = bank;
            k_last = K_AW'(extent-1);
            skip_enable = skip;
            digit_plane = 2'(plane);
            @(negedge clk);
            start = 1'b0;
            run_bank = !bank;
            k_last = '0;
            skip_enable = !skip;
            digit_plane = ~digit_plane;
        end
    endtask

    task automatic check_active_tile(input integer seed, input bit bank,
                                     input integer plane);
        integer issued, elapsed, write_k;
        begin
            issued = 0;
            elapsed = 0;
            write_k = 0;
            while ((frontend_done !== 1'b1) && (elapsed <= K_MAX+4)) begin
                if ((issue_valid !== 1'b0 && issue_valid !== 1'b1) ||
                    (frontend_done !== 1'b0) || (sampled_read !== issue_valid))
                    $fatal(1, "unexpected control/RAM read seed=%0d plane=%0d cycle=%0d", seed, plane, elapsed);
                if (sampled_read) begin
                    if ((issued >= expected_count) || (sampled_bank !== bank) ||
                        (sampled_addr !== expected_addr[issued]) ||
                        (issue_weight !== make_weights(seed, expected_addr[issued])) ||
                        (issue_digit !== expected_digit[issued]) ||
                        (issue_sign !== expected_sign[issued]) || (issue_plane !== 2'(plane)))
                        $fatal(1, "RAM address/PE payload seed=%0d plane=%0d issue=%0d k=%0d", seed, plane, issued, sampled_addr);
                    issued = issued + 1;
                end
                drive_writes(!bank, write_k, K_MAX-1-write_k, seed+15, 2);
                write_k = (write_k+1) % K_MAX;
                @(negedge clk);
                elapsed = elapsed + 1;
            end
            if ((frontend_done !== 1'b1) || (issue_valid !== 1'b0) || (sampled_read !== 1'b0) ||
                (issued != expected_count) || (elapsed != expected_slots+2))
                $fatal(1, "completion seed=%0d plane=%0d issues=%0d/%0d cycles=%0d/%0d",
                       seed, plane, issued, expected_count, elapsed, expected_slots+2);
            total_issues = total_issues + issued;
            completed = completed + 1;
            act_we = 1'b0;
            weight_we = 1'b0;
            @(negedge clk);
            if ((frontend_done !== 1'b0) || (issue_valid !== 1'b0) || (sampled_read !== 1'b0))
                $fatal(1, "extra event seed=%0d plane=%0d", seed, plane);
        end
    endtask

    // Write all physical addresses ahead of the short-tail checks, so the
    // scoreboard can detect any use of previously initialized tail lanes.
    task automatic run_tile(input integer seed, extent, pattern, input bit bank);
        integer k, plane, sparse;
        begin
            for (k=0; k<K_MAX; k=k+1) begin
                drive_writes(bank, K_MAX-1-k, k, seed, pattern);
                @(negedge clk);
            end
            for (plane=0; plane<4; plane=plane+1)
                for (sparse=0; sparse<2; sparse=sparse+1) begin
                    make_expected(seed, extent, pattern, sparse[0], plane);
                    launch(bank, extent, sparse[0], plane);
                    check_active_tile(seed, bank, plane);
                end
        end
    endtask

    initial begin
        integer seed, plane;
        for (plane=0; plane<4; plane=plane+1)
            covered_a8[plane] = '0;
        repeat (3) @(negedge clk);
        rst = 1'b0;
        // Flush a presented issue, then reuse the SRAM contents.
        drive_writes(1'b0, 0, 0, 17, 2);
        @(negedge clk);
        launch(1'b0, 1, 1'b0, 3);
        repeat (2) @(negedge clk);
        if (issue_valid !== 1'b1 || sampled_read !== 1'b1)
            $fatal(1, "reset scenario never reached issue");
        rst = 1'b1;
        @(negedge clk);
        rst = 1'b0;
        repeat (6) begin
            if ((frontend_done !== 1'b0) || (issue_valid !== 1'b0) || (sampled_read !== 1'b0))
                $fatal(1, "stale issue/completion after reset");
            @(negedge clk);
        end
        make_expected(17, 1, 2, 1'b1, 3);
        launch(1'b0, 1, 1'b1, 3);
        check_active_tile(17, 1'b0, 3);
        run_tile(1, K_MAX, 0, 1'b1);
        run_tile(2, K_MAX, 1, 1'b0);
        run_tile(3, K_MAX, 3, 1'b1);
        if (K_MAX >= 17)
            run_tile(4, 17, 2, 1'b0);
        if (K_MAX >= 16)
            run_tile(5, 16, 2, 1'b1);
        if (K_MAX >= 15)
            run_tile(6, 15, 2, 1'b0);
        for (seed=0; seed<256; seed=seed+1)
            run_tile(seed, 1+(seed % K_MAX), 2, seed[0]);
        for (plane=0; plane<4; plane=plane+1)
            if (covered_a8[plane] !== {256{1'b1}})
                $fatal(1, "incomplete A8 sweep for plane %0d", plane);
        $display("FRONTEND_PASS P=%0d C=%0d K_MAX=%0d completed=%0d W_reads_and_issues=%0d A8_values_per_plane=256",
                 P, C, K_MAX, completed, total_issues);
        $finish;
    end
endmodule

`default_nettype wire
