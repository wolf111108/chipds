// =====================================================================
// File / 文件: mm_tile_frontend.sv
// Author: wolf111108 | Contact / 联系: github.com/wolf111108/chipds/issues
// Revision / 版本: 1.0 | Date / 日期: 2026-11-23
// EN: Read A8 from a compute bank, detect shared-zero radix-4 planes,
//     and issue each retained plane with the W4 row for the same K.
// CN: 从计算 bank 预读 A8，跳过跨 token 全零的二位组，用同一 K
//     索引读取 W4，向 PE 每拍最多发射一组。另一 bank 可同时写入。
// Parameters / 参数: P >= 1 tokens (2), C >= 1 channels (6),
//     K_MAX >= 1 rows/bank (64), K_AW = max(1, ceil(log2(K_MAX))).
// Clock/reset / 时钟与复位: posedge clk; synchronous active-high rst,
//     cancels prefetched rows and pending events. SRAM contents persist.
//     同步高复位撤销有效位和完成事件，保留 SRAM 内容。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module mm_tile_frontend #(
    parameter integer P = 2,
    parameter integer C = 6,
    parameter integer K_MAX = 64,
    parameter integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1
) (
    input  wire                   clk,           // Core rising-edge clock.
    input  wire                   rst,           // Flush control on a high edge.
    input  wire                   act_we,        // Write one P-token A row.
    input  wire                   act_bank,      // Host-owned bank, 0 or 1.
    input  wire [K_AW-1:0]        act_addr,      // K row 0..K_MAX-1.
    input  wire [8*P-1:0]         act_data,      // Signed INT8; token 0 at LSB.
    input  wire                   weight_we,     // Write one C-channel W row.
    input  wire                   weight_bank,   // Host-owned bank, 0 or 1.
    input  wire [K_AW-1:0]        weight_addr,   // K row 0..K_MAX-1.
    input  wire [4*C-1:0]         weight_data,   // Signed INT4; col 0 at LSB.
    input  wire                   start,         // One-cycle event from idle.
    input  wire                   run_bank,      // Bank sampled on start.
    input  wire [K_AW-1:0]        k_last,        // Inclusive final K on start.
    input  wire                   skip_enable,   // Sample on start; 0=dense.
    output reg                    issue_valid,   // PE consumes every high edge.
    output reg  [3*P-1:0]         issue_digit,   // Magnitudes 0..4, token 0 low.
    output reg  [P-1:0]           issue_sign,    // 1 for negative A8.
    output reg  [1:0]             issue_plane,   // Significance is 2*plane bits.
    output wire [4*C-1:0]         issue_weight,  // Same-K W row on valid.
    output reg                    frontend_done  // Pulse after final PE issue.
);
    reg                       bank_q;
    reg                       skip_q;
    reg [K_AW-1:0]            last_addr_q;

    // A RAM output holds the next row while the current row issues.
    reg                       pref_valid_q;
    reg [K_AW-1:0]            pref_addr_q;
    wire [8*P-1:0]            pref_data;
    wire [P-1:0]              pref_sign;
    wire [3*P-1:0]            pref_digit [0:3];
    wire [3:0]                pref_keep;

    // Four-bit local mask; first set bit selects the next plane.
    reg                       row_valid_q;
    reg [K_AW-1:0]            row_addr_q;
    reg                       row_last_q;
    reg [3*P-1:0]             row_digit_q [0:3];
    reg [P-1:0]               row_sign_q;
    reg [3:0]                 remaining_q;
    reg                       last_scheduled_q;
    wire [3:0]                after_issue = remaining_q & (remaining_q - 4'd1);
    wire                      can_replace = !row_valid_q || !(|after_issue);
    wire                      take_pref = pref_valid_q && can_replace;
    wire                      pref_last = pref_addr_q == last_addr_q;
    wire                      refill = take_pref && !pref_last;
    wire                      read_a = start || refill;
    wire                      read_a_bank = start ? run_bank : bank_q;
    wire [K_AW-1:0]           next_addr = pref_addr_q + 1'b1;
    wire [K_AW-1:0]           read_a_addr = start ? {K_AW{1'b0}} : next_addr;
    wire                      schedule = row_valid_q && (|remaining_q);
    wire                      finish_row = row_valid_q && can_replace;
    // Four-bit priority encoder; plane is unused when remaining_q is zero.
    wire                      high_pair = !(|remaining_q[1:0]);
    wire                      odd_plane = !remaining_q[0]
                                       && (remaining_q[1] || !remaining_q[2]);
    wire [1:0]                plane = {high_pair, odd_plane};

    // One synchronous A read per K, independent of the number of W reads.
    mm_tile_ram #(
        .WIDTH(8*P),
        .K_MAX(K_MAX),
        .K_AW(K_AW)
    ) u_mm_tile_ram_act (
        .clk(clk),
        .wr_en(act_we),
        .wr_bank(act_bank),
        .wr_addr(act_addr),
        .wr_data(act_data),
        .rd_en(read_a),
        .rd_bank(read_a_bank),
        .rd_addr(read_a_addr),
        .rd_data(pref_data)
    );

    // Its output register is the weight stage of the PE issue interface.
    // A zero mask never enables this RAM in sparse mode.
    mm_tile_ram #(
        .WIDTH(4*C),
        .K_MAX(K_MAX),
        .K_AW(K_AW)
    ) u_mm_tile_ram_weight (
        .clk(clk),
        .wr_en(weight_we),
        .wr_bank(weight_bank),
        .wr_addr(weight_addr),
        .wr_data(weight_data),
        .rd_en(schedule),
        .rd_bank(bank_q),
        .rd_addr(row_addr_q),
        .rd_data(issue_weight)
    );

    // Reuse the baseline two's-complement BSC semantics. For x < 0,
    // abs(x) = unsigned(~x) + 1. Add the 1 to the low digit only, so
    // e.g. -1 has D0=1, -4 has D0=4, -128 is represented exactly.
    genvar token;
    genvar group_no;
    generate
        for (token=0; token<P; token=token+1) begin : g_token
            assign pref_sign[token] = pref_data[8*token+7];
        end
        for (group_no=0; group_no<4; group_no=group_no+1) begin : g_plane
            wire [P-1:0] nonzero;
            for (token=0; token<P; token=token+1) begin : g_token
                wire [1:0] magnitude_bits = pref_data[8*token+2*group_no +: 2]
                                           ^ {2{pref_sign[token]}};
                if (group_no == 0) begin : g_lsb
                    assign pref_digit[group_no][3*token +: 3] =
                        {1'b0, magnitude_bits} + {2'b0, pref_sign[token]};
                    assign nonzero[token] = (|magnitude_bits) || pref_sign[token];
                end else begin : g_upper
                    assign pref_digit[group_no][3*token +: 3] =
                        {1'b0, magnitude_bits};
                    assign nonzero[token] = |magnitude_bits;
                end
            end
            assign pref_keep[group_no] = !skip_q || (|nonzero);
        end
    endgenerate

    // Build next row and retire previous row at the same edge. After
    // startup the work per K is max(1, number of retained planes).
    always @(posedge clk) begin
        if (rst) begin
            pref_valid_q <= 1'b0;
            row_valid_q <= 1'b0;
            issue_valid <= 1'b0;
            last_scheduled_q <= 1'b0;
            frontend_done <= 1'b0;
        end else begin
            if (start) begin
                bank_q <= run_bank;
                skip_q <= skip_enable;
                last_addr_q <= k_last;
            end
            if (read_a)
                pref_addr_q <= read_a_addr;
            if (read_a || take_pref)
                pref_valid_q <= read_a;
            if (can_replace)
                row_valid_q <= pref_valid_q;
            if (take_pref) begin
                row_addr_q <= pref_addr_q;
                row_last_q <= pref_last;
                row_sign_q <= pref_sign;
                remaining_q <= pref_keep;
            end else if (schedule) begin
                remaining_q <= after_issue;
            end
            issue_valid <= schedule;
            if (schedule) begin
                issue_digit <= row_digit_q[plane];
                issue_sign <= row_sign_q;
                issue_plane <= plane;
            end
            last_scheduled_q <= finish_row && row_last_q;
            frontend_done <= last_scheduled_q;
        end
    end

    // Payload is qualified by row_valid_q; these FFs need no reset.
    generate
        for (group_no=0; group_no<4; group_no=group_no+1) begin : g_stage
            always @(posedge clk) begin
                if (take_pref)
                    row_digit_q[group_no] <= pref_digit[group_no];
            end
        end
    endgenerate
endmodule

`default_nettype wire
