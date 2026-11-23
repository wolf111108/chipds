// =====================================================================
// File / 文件: v2_result_drain.sv
// Author: wolf111108 | Contact / 联系: github.com/wolf111108/chipds/issues
// Revision / 版本: 1.0, 2026-11-23
// EN: Row-major PE readout, channel scale RAM and buffered FP32 stream.
// CN: 按行读出局部 ACC，查询列指数并流水反量化，缓冲输出反压。
// Parameters / 参数: P rows (2), C columns (16); ROW_W/COL_W are the
// corresponding address widths, at least one bit / 行列地址至少一位。
// One rising-edge clock, synchronous high reset cancels the stream.
// 同步高复位撤销在途读出；指数 RAM 由外围写入。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module v2_result_drain #(
    parameter integer P = 2,
    parameter integer C = 16,
    parameter integer ROW_W = (P > 1) ? $clog2(P) : 1,
    parameter integer COL_W = (C > 1) ? $clog2(C) : 1
) (
    input  wire                    clk,       // Core clock.
    input  wire                    rst,       // Flush read and output ownership.
    input  wire                    start,     // One pulse with ACC stable.
    input  wire                    cfg_we,    // Write one column before drain.
    input  wire [COL_W-1:0]        cfg_col,   // Destination column of cfg_exp.
    input  wire signed [6:0]       cfg_exp,   // log2 of the dequant scale.
    output reg  [ROW_W-1:0]        read_row,  // Sampled by PE at rising edge N.
    output reg  [COL_W-1:0]        read_col,  // Channel address at edge N.
    input  wire signed [31:0]      read_sum,  // PE result available after N+1.
    output wire                    out_valid, // High while a beat is available.
    input  wire                    out_ready, // Consumer accepts on valid/ready.
    output wire [ROW_W-1:0]        out_row,   // Held stable while stalled.
    output wire [COL_W-1:0]        out_col,   // Held stable while stalled.
    output wire signed [31:0]      out_acc,   // Raw sum accompanying the FP32.
    output wire [31:0]             out_fp32,  // Dequantized result, IEEE bits.
    output wire                    out_last   // Final coordinate of the block.
);
    // Reserve space at address issue time for the fixed-latency read/FP pipe.
    // A 16-entry ring covers the 2 read stages and 4 conversion stages.
    localparam integer PTR_W = 4;
    localparam integer DEPTH = 1 << PTR_W;
    localparam integer TAG_W = 1 + ROW_W + COL_W;
    localparam [ROW_W-1:0] LAST_ROW = ROW_W'(P-1);
    localparam [COL_W-1:0] LAST_COL = COL_W'(C-1);
    reg sending_q;
    reg [PTR_W:0] outstanding_q;
    wire launch = sending_q && !outstanding_q[PTR_W];
    wire last_address = (read_row == LAST_ROW) && (read_col == LAST_COL);
    wire pop = out_valid && out_ready;

    always @(posedge clk) begin
        if (rst) begin
            sending_q <= 1'b0;
            outstanding_q <= '0;
        end else begin
            if (start) begin
                sending_q <= 1'b1;
                read_row <= '0;
                read_col <= '0;
            end else if (launch) begin
                if (read_col == LAST_COL) begin
                    read_col <= '0;
                    read_row <= read_row + 1'b1;
                end else begin
                    read_col <= read_col + 1'b1;
                end
                if (last_address)
                    sending_q <= 1'b0;
            end
            case ({launch, pop})
                2'b10: outstanding_q <= outstanding_q + 1'b1;
                2'b01: outstanding_q <= outstanding_q - 1'b1;
                default: ; // Both or neither leaves the reservation count unchanged.
            endcase
        end
    end

    // Capture the external write before it drives the scale RAM. Delay the
    // read address by the same edge using tag0_q, keeping PE data and scale
    // aligned even when the final column write coincides with drain start.
    reg cfg_we_q;
    reg [COL_W-1:0] cfg_col_q;
    reg signed [6:0] cfg_exp_q;
    always @(posedge clk) begin
        cfg_we_q <= cfg_we && !rst;
        cfg_col_q <= cfg_col;
        cfg_exp_q <= cfg_exp;
    end

    reg signed [6:0] scales [0:C-1];
    reg signed [6:0] exp1_q;
    reg [TAG_W-1:0] tag0_q;
    reg [TAG_W-1:0] tag1_q;
    reg [1:0] read_valid_q;
    always @(posedge clk) begin
        if (cfg_we_q)
            scales[cfg_col_q] <= cfg_exp_q;
        if (launch)
            tag0_q <= {last_address, read_row, read_col};
        if (read_valid_q[0])
            exp1_q <= scales[tag0_q[COL_W-1:0]];
        tag1_q <= tag0_q;
        if (rst)
            read_valid_q <= 2'b0;
        else
            read_valid_q <= {read_valid_q[0], launch};
    end

    wire push;
    wire signed [31:0] converted_acc;
    wire [31:0] converted_fp32;
    wire [TAG_W-1:0] converted_tag;
    v2_dequant #(.TAG_W(TAG_W)) u_v2_dequant (
        .clk(clk),
        .rst(rst),
        .in_valid(read_valid_q[1]),
        .in_acc(read_sum),
        .in_exp(exp1_q),
        .in_tag(tag1_q),
        .out_valid(push),
        .out_acc(converted_acc),
        .out_fp32(converted_fp32),
        .out_tag(converted_tag)
    );

    reg [PTR_W:0] wr_ptr_q;
    reg [PTR_W:0] rd_ptr_q;
    reg [63+TAG_W:0] fifo [0:DEPTH-1];
    always @(posedge clk) begin
        if (rst) begin
            wr_ptr_q <= '0;
            rd_ptr_q <= '0;
        end else begin
            if (push) begin
                fifo[wr_ptr_q[PTR_W-1:0]] <= {converted_tag, converted_acc, converted_fp32};
                wr_ptr_q <= wr_ptr_q + 1'b1;
            end
            if (pop)
                rd_ptr_q <= rd_ptr_q + 1'b1;
        end
    end
    assign out_valid = (rd_ptr_q != wr_ptr_q);
    assign {out_last, out_row, out_col, out_acc, out_fp32} = fifo[rd_ptr_q[PTR_W-1:0]];
endmodule

`default_nettype wire
