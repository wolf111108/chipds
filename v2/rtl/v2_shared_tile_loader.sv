// File / 文件: v2_shared_tile_loader.sv | Author: wolf111108
// 共享 BRAM 按 128 位字编址。每个描述符可独立选择装载 IA、权重或两者。
// Shared BRAM and tile mover. Source addresses count 128-bit words; each row
// starts on a word boundary, with low-numbered lanes in the low bits.
// Commands read A rows followed by W rows and write the selected local bank.
// For 2/4/8-word W rows, an aligned W base reads a complete row each cycle.
// All control is synchronous to clk. Reset cancels transfers and preserves RAM.
`timescale 1ns/1ps
`default_nettype none

module v2_shared_tile_loader #(
    parameter integer P = 8,
    parameter integer C = 256,
    parameter integer K_MAX = 768,
    parameter integer SHARED_WORDS = 183552,
    localparam integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1,
    localparam integer WORD_AW = (SHARED_WORDS > 1) ? $clog2(SHARED_WORDS) : 1
) (
    input  wire               clk,
    input  wire               rst,
    input  wire               wr_valid,
    output wire               wr_ready,
    input  wire [WORD_AW-1:0] wr_word_addr,
    input  wire [127:0]       wr_data,
    input  wire               load_valid,
    output wire               load_ready,
    input  wire               load_act,
    input  wire               load_weight,
    input  wire               load_bank,
    input  wire [K_AW-1:0]    load_k_last,
    input  wire [WORD_AW-1:0] load_act_base,
    input  wire [WORD_AW-1:0] load_weight_base,
    output reg                load_busy,
    output reg                load_done,
    output reg                load_error,
    output wire               act_we,
    output wire               weight_we,
    output reg                tile_bank,
    output wire [K_AW-1:0]    tile_addr,
    output wire [8*P-1:0]     act_data,
    output wire [4*C-1:0]     weight_data
);
    localparam integer ACT_WORDS = (8*P + 127) / 128;
    localparam integer WEIGHT_WORDS = (4*C + 127) / 128;
    localparam integer MAX_WORDS = (ACT_WORDS > WEIGHT_WORDS) ? ACT_WORDS : WEIGHT_WORDS;
    localparam integer PART_W = (MAX_WORDS > 1) ? $clog2(MAX_WORDS) : 1;
    localparam integer STRIPES = (WEIGHT_WORDS <= 8 && SHARED_WORDS >= WEIGHT_WORDS
                               && (WEIGHT_WORDS & (WEIGHT_WORDS-1)) == 0) ? WEIGHT_WORDS : 1;
    localparam integer STRIPE_BITS = $clog2(STRIPES);
    localparam integer STRIPE_W = (STRIPE_BITS > 0) ? STRIPE_BITS : 1;
    // Allow base + (k_last+1)*row_words to exceed the address width.
    localparam integer SIZE_W = K_AW + $clog2(MAX_WORDS+1) + 1;
    localparam integer CHECK_W = ((SIZE_W > WORD_AW) ? SIZE_W : WORD_AW) + 1;
    wire [CHECK_W-1:0] rows = CHECK_W'(load_k_last) + 1'b1;
    wire [CHECK_W-1:0] act_end = CHECK_W'(load_act_base) + rows * CHECK_W'(ACT_WORDS);
    wire [CHECK_W-1:0] weight_end = CHECK_W'(load_weight_base) + rows * CHECK_W'(WEIGHT_WORDS);
    wire valid_descriptor = (load_act || load_weight)
                         && (CHECK_W'(load_k_last) < CHECK_W'(K_MAX))
                         && (!load_act || act_end <= CHECK_W'(SHARED_WORDS))
                         && (!load_weight || weight_end <= CHECK_W'(SHARED_WORDS));

    assign load_ready = !rst && !load_busy;
    reg reading_q;
    reg weight_q;
    reg copy_act_q;
    reg copy_weight_q;
    reg [WORD_AW-1:0] act_base_q;
    reg [WORD_AW-1:0] weight_base_q;
    reg [WORD_AW:0] act_end_q;
    reg [WORD_AW:0] weight_end_q;
    // Lock exactly the enabled source ranges until the final local write.
    // Other words can be filled concurrently using the BRAM's write port.
    wire [WORD_AW:0] wr_addr_ext = {1'b0, wr_word_addr};
    wire hits_act = copy_act_q && wr_word_addr >= act_base_q && wr_addr_ext < act_end_q;
    wire hits_weight = copy_weight_q && wr_word_addr >= weight_base_q && wr_addr_ext < weight_end_q;
    assign wr_ready = !rst && (wr_addr_ext < (WORD_AW+1)'(SHARED_WORDS))
                   && (!load_busy || (!hits_act && !hits_weight));
    reg [WORD_AW-1:0] read_addr_q;
    reg [K_AW-1:0] row_q;
    reg [K_AW-1:0] last_row_q;
    reg [PART_W-1:0] part_q;
    wire parallel_read = STRIPES > 1 && weight_q
                       && ((weight_base_q & WORD_AW'(STRIPES-1)) == '0);
    wire last_part = parallel_read || (weight_q ? (part_q == PART_W'(WEIGHT_WORDS-1))
                                                : (part_q == PART_W'(ACT_WORDS-1)));
    wire last_operand_word = last_part && (row_q == last_row_q);
    wire last_command_word = last_operand_word && (weight_q || !copy_weight_q);

    // Consecutive host words reside in consecutive physical banks. Each
    // bank infers a synchronous 1R1W RAM; the last stripe may be partial.
    wire [STRIPE_W-1:0] read_stripe = STRIPE_W'(read_addr_q & WORD_AW'(STRIPES-1));
    wire [STRIPE_W-1:0] write_stripe = STRIPE_W'(wr_word_addr & WORD_AW'(STRIPES-1));
    wire [128*STRIPES-1:0] stripe_data;
    genvar bank;
    generate for (bank = 0; bank < STRIPES; bank = bank + 1) begin : g_stripe
        localparam integer BANK_DEPTH = (SHARED_WORDS + STRIPES-1-bank) / STRIPES;
        localparam integer BANK_AW = (BANK_DEPTH > 1) ? $clog2(BANK_DEPTH) : 1;
        (* ram_style = "block" *) reg [127:0] memory [0:BANK_DEPTH-1];
        reg [127:0] data_q;
        always @(posedge clk) begin
            if (wr_valid && wr_ready && write_stripe == STRIPE_W'(bank))
                memory[BANK_AW'(wr_word_addr >> STRIPE_BITS)] <= wr_data;
            if (reading_q && (parallel_read || read_stripe == STRIPE_W'(bank)))
                data_q <= memory[BANK_AW'(read_addr_q >> STRIPE_BITS)];
        end
        assign stripe_data[128*bank +: 128] = data_q;
    end endgenerate

    // Align the destination and end flags with the synchronous RAM response.
    reg response_q;
    reg response_weight_q;
    reg response_row_end_q;
    reg response_command_end_q;
    reg response_parallel_q;
    reg [STRIPE_W-1:0] response_stripe_q;
    wire [127:0] scalar_word = stripe_data[128*response_stripe_q +: 128];
    reg [PART_W-1:0] response_part_q;
    reg [K_AW-1:0] response_row_q;
    assign act_we = !rst && response_q && response_row_end_q && !response_weight_q;
    assign weight_we = !rst && response_q && response_row_end_q && response_weight_q;
    assign tile_addr = response_row_q;

    // Hold earlier words of a row. The last word travels straight from the
    // BRAM read register to the destination write port on the response edge.
    wire [4*C-1:0] scalar_weight;
    genvar word_index;
    generate for (word_index = 0; word_index < MAX_WORDS; word_index = word_index + 1) begin : g_word
        if (word_index+1 < MAX_WORDS) begin : g_hold
            reg [127:0] data_q;
            always @(posedge clk)
                if (response_q && !response_row_end_q && response_part_q == PART_W'(word_index))
                    data_q <= scalar_word;
            if (word_index+1 < ACT_WORDS) begin : g_act_slice
                assign act_data[128*word_index +: 128] = data_q;
            end
            if (word_index+1 < WEIGHT_WORDS) begin : g_weight_slice
                assign scalar_weight[128*word_index +: 128] = data_q;
            end
        end
    end endgenerate
    localparam integer ACT_TAIL = 8*P - 128*(ACT_WORDS-1);
    localparam integer WEIGHT_TAIL = 4*C - 128*(WEIGHT_WORDS-1);
    assign act_data[8*P-1 -: ACT_TAIL] = scalar_word[ACT_TAIL-1:0];
    assign scalar_weight[4*C-1 -: WEIGHT_TAIL] = scalar_word[WEIGHT_TAIL-1:0];
    assign weight_data = response_parallel_q ? (4*C)'(stripe_data) : scalar_weight;

    always @(posedge clk) begin
        if (rst) begin
            reading_q <= 1'b0;
            response_q <= 1'b0;
            load_busy <= 1'b0;
            load_done <= 1'b0;
            load_error <= 1'b0;
        end else begin
            load_done <= 1'b0;
            load_error <= 1'b0;
            response_q <= reading_q;

            if (load_valid && load_ready) begin
                if (valid_descriptor) begin
                    load_busy <= 1'b1;
                    reading_q <= 1'b1;
                    tile_bank <= load_bank;
                    weight_q <= !load_act;
                    copy_act_q <= load_act;
                    copy_weight_q <= load_weight;
                    act_base_q <= load_act_base;
                    weight_base_q <= load_weight_base;
                    act_end_q <= (WORD_AW+1)'(act_end);
                    weight_end_q <= (WORD_AW+1)'(weight_end);
                    read_addr_q <= load_act ? load_act_base : load_weight_base;
                    row_q <= '0;
                    last_row_q <= load_k_last;
                    part_q <= '0;
                end else begin
                    load_done <= 1'b1;
                    load_error <= 1'b1;
                end
            end

            if (reading_q) begin
                response_weight_q <= weight_q;
                response_parallel_q <= parallel_read;
                response_stripe_q <= read_stripe;
                response_row_q <= row_q;
                response_part_q <= part_q;
                response_row_end_q <= last_part;
                response_command_end_q <= last_command_word;
                read_addr_q <= read_addr_q + (parallel_read ? WORD_AW'(STRIPES) : WORD_AW'(1));
                if (last_part) begin
                    part_q <= '0;
                    row_q <= row_q + 1'b1;
                end else begin
                    part_q <= part_q + 1'b1;
                end

                if (last_command_word) begin
                    reading_q <= 1'b0;
                end else if (last_operand_word) begin
                    weight_q <= 1'b1;
                    read_addr_q <= weight_base_q;
                    row_q <= '0;
                end
            end

            if (response_q && response_command_end_q) begin
                load_busy <= 1'b0;
                load_done <= 1'b1;
            end
        end
    end
endmodule

`default_nettype wire
