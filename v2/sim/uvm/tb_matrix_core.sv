// File: tb_matrix_core.sv
// Author: wolf111108
// EN: Pin-level UVM test for signed digit-plane sums, buffer overlap, and FP32 drain.
// 中文：针脚级 UVM 验证，覆盖单平面有符号部分和、双缓冲并发写入及 FP32 排出。
`timescale 1ns/1ps
`include "uvm_macros.svh"

`ifndef TEST_P
`define TEST_P 4
`endif
`ifndef TEST_C
`define TEST_C 7
`endif
`ifndef TEST_K
`define TEST_K 17
`endif

package matrix_dims;
    parameter int P = `TEST_P, C = `TEST_C, K_MAX = `TEST_K;
    localparam int ROW_W = P <= 1 ? 1 : $clog2(P);
    localparam int COL_W = C <= 1 ? 1 : $clog2(C);
    localparam int K_AW = K_MAX <= 1 ? 1 : $clog2(K_MAX);
endpackage

interface matrix_if(input logic clk);
    import matrix_dims::*;
    bit rst = 1;
    bit act_we, act_bank, weight_we, weight_bank, cfg_we;
    bit compute, compute_bank, first_tile, skip_enable, drain, out_ready;
    bit [K_AW-1:0] act_addr, weight_addr, k_last;
    bit [1:0] digit_plane;
    bit [P*8-1:0] act_data;
    bit [C*4-1:0] weight_data;
    bit [COL_W-1:0] cfg_col;
    bit signed [6:0] cfg_exp;
    wire cmd_ready, compute_done, drain_done, issue_valid, out_valid, out_last;
    wire [ROW_W-1:0] out_row;
    wire [COL_W-1:0] out_col;
    wire signed [31:0] out_acc;
    wire [31:0] out_fp32;

    clocking sample @(posedge clk);
        default input #1step;
        input rst, act_we, act_bank, act_addr, act_data;
        input weight_we, weight_bank, weight_addr, weight_data;
        input cfg_we, cfg_col, cfg_exp;
        input compute, compute_bank, first_tile, k_last, skip_enable, digit_plane, drain;
        input cmd_ready, compute_done, drain_done, issue_valid;
        input out_ready, out_valid, out_row, out_col, out_acc, out_fp32, out_last;
    endclocking

    // EN: A stalled result must survive through the next sampling edge.
    // 中文：输出反压时，有效位及其负载必须保持到下一次采样。
    assert property (@(posedge clk) disable iff (rst)
        out_valid && !out_ready |=> out_valid &&
        $stable({out_row, out_col, out_acc, out_fp32, out_last}))
        else $fatal(1, "Output changed while stalled");
endinterface

package matrix_uvm_pkg;
    import uvm_pkg::*;
    import matrix_dims::*;

    class matrix_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(matrix_scoreboard)
        virtual matrix_if vif;
        logic signed [7:0] activations[2][K_MAX][P];
        logic signed [3:0] weights[2][K_MAX][C];
        logic signed [6:0] exponents[C];
        int signed accum[P][C], last_result[P][C];
        int unsigned cycle, start_cycle, issued, expected_issues;
        int unsigned tile_cycles, row_count, drains, words, stalls, overlaps;
        bit calculating, draining, active_bank;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        // EN: Scale in binary64, then convert its fraction to binary32 with ties-to-even.
        // 中文：先用 binary64 精确缩放，再将其尾数按就近取偶转换到 binary32。
        function automatic bit [31:0] fp32_reference(int signed value, int signed exponent);
            real exact_value;
            bit [63:0] dbl;
            bit [30:0] mag;
            bit [7:0] biased_exp;
            if (value == 0) return 32'b0;
            exact_value = $itor(value) * (2.0 ** exponent);
            dbl = $realtobits(exact_value);
            // An int32 scaled by 2^[-64,63] is either zero or binary32 normal.
            biased_exp = 8'(int'(dbl[62:52]) - 1023 + 127);
            mag = {biased_exp, dbl[51:29]};
            if (dbl[28] && (|dbl[27:0] || mag[0])) mag++;
            return {dbl[63], mag};
        endfunction

        function void model_tile();
            int signed a, magnitude, digit, w;
            int plane, plane_weight;
            bit keep, bank;
            bank = vif.sample.compute_bank;
            plane = int'(vif.sample.digit_plane);
            plane_weight = 1 << (2 * plane);
            if (vif.sample.first_tile)
                foreach (accum[p,c]) accum[p][c] = 0;
            expected_issues = 0;
            for (int k = 0; k <= int'(vif.sample.k_last); k++) begin
                keep = 0;
                for (int p = 0; p < P; p++) begin
                    a = int'(activations[bank][k][p]);
                    magnitude = a < 0 ? -1-a : a;
                    digit = (magnitude / plane_weight) % 4;
                    if (a < 0)
                        digit = -(digit + int'(plane == 0));
                    keep |= digit != 0;
                    for (int c = 0; c < C; c++) begin
                        w = int'(weights[bank][k][c]);
                        accum[p][c] += digit * w;
                    end
                end
                if (keep || !vif.sample.skip_enable) expected_issues++;
            end
        endfunction

        function void observe();
            int row, col;
            bit [31:0] fp;
            cycle++;
            if (vif.sample.rst) begin
                calculating = 0;
                draining = 0;
                return;
            end
            if (vif.sample.act_we)
                for (int p = 0; p < P; p++)
                    activations[vif.sample.act_bank][vif.sample.act_addr][p] =
                        vif.sample.act_data[8*p+:8];
            if (vif.sample.weight_we)
                for (int c = 0; c < C; c++)
                    weights[vif.sample.weight_bank][vif.sample.weight_addr][c] =
                        vif.sample.weight_data[4*c+:4];
            if (vif.sample.cfg_we)
                exponents[vif.sample.cfg_col] = vif.sample.cfg_exp;
            if (calculating && !vif.sample.compute_done && (vif.sample.act_we || vif.sample.weight_we)) begin
                if ((vif.sample.act_we && vif.sample.act_bank == active_bank) ||
                    (vif.sample.weight_we && vif.sample.weight_bank == active_bank))
                    `uvm_fatal("BANK", "Stimulus overwrote the computing bank")
                overlaps++;
            end
            if (vif.sample.issue_valid) begin
                if (!calculating) `uvm_error("ISSUE", "Group outside compute")
                issued++;
            end
            if (vif.sample.compute_done) begin
                if (!calculating || issued != expected_issues)
                    `uvm_error("ISSUES", $sformatf("issued=%0d expected=%0d active=%b",
                                                   issued, expected_issues, calculating))
                calculating = 0;
                tile_cycles += cycle - start_cycle;
            end
            if (vif.sample.out_valid) begin
                if (!draining || row_count >= P*C)
                    `uvm_fatal("OUTPUT", "Duplicate or unsolicited output")
                row = row_count / C;
                col = row_count % C;
                fp = fp32_reference(accum[row][col], int'(exponents[col]));
                if ({vif.sample.out_row, vif.sample.out_col, vif.sample.out_last,
                     vif.sample.out_acc, vif.sample.out_fp32} !==
                    {ROW_W'(row), COL_W'(col), (row_count == P*C-1), accum[row][col], fp})
                    `uvm_fatal("GEMM", $sformatf(
                        "[%0d,%0d] ACC=%0d FP=%08h got [%0d,%0d] ACC=%0d FP=%08h last=%b",
                        row, col, accum[row][col], fp, vif.sample.out_row, vif.sample.out_col,
                        vif.sample.out_acc, vif.sample.out_fp32, vif.sample.out_last))
                if (vif.sample.out_ready) begin
                    last_result[row][col] = vif.sample.out_acc;
                    row_count++;
                    words++;
                end else stalls++;
            end
            if (vif.sample.drain_done) begin
                if (!draining || row_count != P*C)
                    `uvm_error("DRAIN", $sformatf("accepted %0d of %0d", row_count, P*C))
                draining = 0;
                drains++;
            end
            if (vif.sample.compute && vif.sample.cmd_ready) begin
                if (calculating || draining) `uvm_fatal("ORDER", "Overlapping commands")
                model_tile();
                active_bank = vif.sample.compute_bank;
                calculating = 1;
                start_cycle = cycle;
                issued = 0;
            end
            if (vif.sample.drain && vif.sample.cmd_ready) begin
                if (calculating || draining) `uvm_fatal("ORDER", "Early drain")
                draining = 1;
                row_count = 0;
            end
        endfunction

        task run_phase(uvm_phase phase);
            forever begin
                @(vif.sample);
                observe();
            end
        endtask
    endclass

    `include "matrix_test.svh"
endpackage

module tb_matrix_core;
    import uvm_pkg::*;
    import matrix_uvm_pkg::*;
    import matrix_dims::*;
    bit clk;
    always #2.5 clk = !clk;
    matrix_if pins(clk);
    v2_gemm_core #(.P(P), .C(C), .K_MAX(K_MAX)) dut (
        .clk(clk), .rst(pins.rst),
        .act_we(pins.act_we), .act_bank(pins.act_bank), .act_addr(pins.act_addr),
        .act_data(pins.act_data), .weight_we(pins.weight_we), .weight_bank(pins.weight_bank),
        .weight_addr(pins.weight_addr), .weight_data(pins.weight_data), .cfg_we(pins.cfg_we),
        .cfg_col(pins.cfg_col), .cfg_exp(pins.cfg_exp), .compute(pins.compute),
        .compute_bank(pins.compute_bank), .first_tile(pins.first_tile), .k_last(pins.k_last),
        .skip_enable(pins.skip_enable), .digit_plane(pins.digit_plane),
        .drain(pins.drain), .cmd_ready(pins.cmd_ready),
        .compute_done(pins.compute_done), .drain_done(pins.drain_done), .issue_valid(pins.issue_valid),
        .out_valid(pins.out_valid), .out_ready(pins.out_ready), .out_row(pins.out_row),
        .out_col(pins.out_col), .out_acc(pins.out_acc), .out_fp32(pins.out_fp32), .out_last(pins.out_last)
    );
    initial begin
        uvm_config_db#(virtual matrix_if)::set(null, "uvm_test_top", "pins", pins);
        run_test("matrix_test");
    end
endmodule
