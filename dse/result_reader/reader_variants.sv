// Experimental drop-in M10 readers for the VC709 DSE. The shipped global
// mux is compiled from rtl_v2/output/result_reader.v in its own build.
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"

`ifdef READER_DSE_TOP
module result_reader #(
`else
module dse_reader #(
`endif
`ifdef READER_DSE_GROUPED
    parameter GROUPED = 1
`else
    parameter GROUPED = 0
`endif
) (
    input  wire clk, rst, start, emit_enable,
    input  wire [`V2_CMD_W-1:0] context_i,
    input  wire [`V2_P*`V2_C*32-1:0] sum_tile,
    input  wire [`V2_C*64-1:0] qtable,
    output wire qin_valid,
    input  wire qin_ready,
    output reg  [`V2_QIN_W-1:0] qin_payload,
    output wire reader_empty
);
    localparam LANES = `V2_P * `V2_C;
    reg [3:0] token_q;
    reg [8:0] channel_q;
    reg issued_all_q, out_valid_q;
    wire [3:0] m_count = context_i[91:88];
    wire [8:0] n_count = context_i[100:92];
    wire last_channel = channel_q == n_count - 9'd1;
    wire last = last_channel && token_q == m_count - 4'd1;
    wire first = (token_q == 0) && (channel_q == 0);
    wire [31:0] m = context_i[55:24] + token_q;
    wire [31:0] n = context_i[87:56] + channel_q;
    wire [81:0] meta = {last, first, n, m, context_i[23:8]};
    wire [38:0] param_word = qtable[channel_q*64 +: 39]; // exp7, bias32
    wire int4_out = context_i[122:119] == 4'd4;

    wire step = emit_enable && (!out_valid_q || qin_ready);
    wire advance, pending;
    wire row_end = GROUPED ? last_channel : channel_q == `V2_C-1;
    assign qin_valid = !rst && !start && emit_enable && out_valid_q;
    assign reader_empty = issued_all_q && !pending && !out_valid_q;

    // The cursor names the next word to issue. Empty also accounts for
    // issued words still held in either pipeline slot.
    always @(posedge clk) begin
        if (rst || start) begin
            token_q <= 0;
            channel_q <= 0;
            issued_all_q <= rst;
        end else if (advance) begin
            if (last) begin
                issued_all_q <= 1;
            end else if (row_end) begin
                token_q <= token_q + 1'b1;
                channel_q <= 0;
            end else begin
                channel_q <= channel_q + 1'b1;
            end
        end
    end

    generate if (GROUPED) begin : g_groups
        localparam GROUP_SIZE = 32;
        localparam GROUPS = LANES / GROUP_SIZE;
        localparam SELECT_W = GROUPS > 1 ? $clog2(GROUPS) : 1;
        wire [$clog2(LANES)-1:0] lane = token_q * `V2_C + channel_q;
        // (next token * C) modulo 32. C=48/16 alternates row offsets 0/16.
        wire [4:0] next_row_offset = (token_q + 1'b1) * `V2_C;
        reg [31:0] local_word_q [0:GROUPS-1];
        reg [SELECT_W-1:0] group_q;
        reg [39:0] format_param_q;
        reg [81:0] meta_q;
        reg stage_valid_q;
        assign pending = stage_valid_q;
        assign advance = step && !issued_all_q;

        for (genvar g = 0; g < GROUPS; g = g+1) begin : g_local
            wire [32*GROUP_SIZE-1:0] words = sum_tile[g*32*GROUP_SIZE +: 32*GROUP_SIZE];
            // Keep the five select FFs local to this group's 32 word muxes.
            (* DONT_TOUCH = "yes" *) reg [4:0] word_offset_q;
            always @(posedge clk) begin
                if (rst || start)
                    word_offset_q <= 5'd0;
                else if (advance)
                    word_offset_q <= last_channel ? next_row_offset : word_offset_q + 5'd1;
            end
            always @(posedge clk)
                if (advance)
                    local_word_q[g] <= words[word_offset_q*32 +: 32];
        end
        always @(posedge clk) begin
            if (advance) begin
                group_q <= lane >> 5;
                format_param_q <= {int4_out, param_word};
                meta_q <= meta;
            end
            if (rst || start) begin
                stage_valid_q <= 0;
                out_valid_q <= 0;
            end else if (step) begin
                stage_valid_q <= !issued_all_q;
                out_valid_q <= stage_valid_q;
                if (stage_valid_q)
                    qin_payload <= {format_param_q, local_word_q[group_q], meta_q};
            end
        end
    end else begin : g_shift
        // One parallel capture at EMIT, then a constant one-lane shift.
        // On short rows the chain walks the physical padding with valid low.
        reg [32*LANES-1:0] words_q;
        reg loaded_q;
        assign pending = 1'b0;
        assign advance = step && loaded_q && !issued_all_q;
        always @(posedge clk) begin
            if (rst || start) begin
                loaded_q <= 0;
                out_valid_q <= 0;
            end else if (step) begin
                out_valid_q <= advance && channel_q < n_count;
                if (!loaded_q && !issued_all_q) begin
                    words_q <= sum_tile;
                    loaded_q <= 1;
                end else if (advance) begin
                    words_q <= words_q >> 32;
                    if (channel_q < n_count)
                        qin_payload <= {int4_out, param_word, words_q[31:0], meta};
                end
            end
        end
    end endgenerate
endmodule
`default_nettype wire
