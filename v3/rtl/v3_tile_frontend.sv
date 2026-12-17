// =====================================================================
// File / 文件: mm_tile_frontend.sv
// Author: wolf111108 | Contact / 联系: github.com/wolf111108/chipds/issues
// EN: Detect one digit plane across 16 K positions. Issue the retained
//     K addresses in order, using each address to read one W4 row.
// CN: 对指定平面并行检测 16 个 K，在有效位置中依次选址读权重。
// Parameters: P >= 1 tokens, C >= 1 channels, K_MAX >= 1 rows/bank.
// Clock/reset: posedge clk; synchronous active-high rst cancels pending
// windows and issues. The host owns writes to the other tile bank.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module v3_tile_frontend #(
    parameter integer P = 2,
    parameter integer C = 6,
    parameter integer K_MAX = 64,
    parameter integer K_AW = (K_MAX > 1) ? $clog2(K_MAX) : 1,
    parameter integer RESIDENT_TILES = 0,
    parameter bit IA_WINDOW_WRITE = 0, // One aligned 16-K word per IA write when enabled.
    localparam integer HALF_BUFFERS = RESIDENT_TILES == 2,
    localparam integer A_ADDR_W = HALF_BUFFERS ? 14 : ((K_MAX > 1) ? $clog2(K_MAX) : 1),
    localparam integer W_ADDR_W = HALF_BUFFERS ? 12 : ((K_MAX > 1) ? $clog2(K_MAX) : 1),
    localparam integer A_BANK_W = RESIDENT_TILES == 1 ? 3 : 1,
    localparam integer W_BANK_W = RESIDENT_TILES == 1 ? 5 : 1,
`ifdef V2_ROW_ZERO_GATE
    localparam integer PAIR_COUNT = (P/2 > 0) ? (P/2) : 1,
    localparam integer RB_COUNT = (C + 23) / 24,
`endif
    localparam integer PAIR_W = HALF_BUFFERS ? 24 : RESIDENT_TILES ? A_BANK_W+W_BANK_W : 1
) (
    input  wire                   clk,
    input  wire                   rst,
    input  wire                   act_we,
    input  wire [A_BANK_W-1:0] act_bank,
    input  wire [A_ADDR_W-1:0]        act_addr,
    input  wire [(IA_WINDOW_WRITE ? 16 : 1)*8*P-1:0]         act_data, // K-major, token 0 in low byte.
    input  wire                   weight_we,
    input  wire [W_BANK_W-1:0] weight_bank,
    input  wire [W_ADDR_W-1:0]        weight_addr,
    input  wire [4*C-1:0]         weight_data,   // C signed W4; col 0 at LSB.
    input  wire                   start,         // Pulse from idle.
    input  wire [PAIR_W-1:0] run_bank,
    input  wire [K_AW-1:0]        k_last,        // Inclusive K limit.
    input  wire [1:0]             digit_plane,   // 0=least significant plane.
    input  wire                   skip_enable,   // 0 emits even zero digits.
    output reg                    issue_valid,
    output reg  [3*P-1:0]         issue_digit,   // Unweighted magnitudes 0..4.
    output reg  [P-1:0]           issue_sign,
    output reg  [1:0]             issue_plane,   // Tag for observation.
    output wire [4*C-1:0]         issue_weight,  // W at the selected absolute K.
`ifdef V2_ROW_ZERO_GATE
    output wire [PAIR_COUNT*RB_COUNT-1:0] issue_pair_ce,
    output wire [P-1:0]                   issue_row_valid,
`endif
    output reg                    frontend_done
);
    localparam integer WINDOW_SIZE = 16;
    localparam integer WINDOW_COUNT = (K_MAX + WINDOW_SIZE - 1) / WINDOW_SIZE;
    localparam integer WINDOW_AW = (WINDOW_COUNT > 1) ? $clog2(WINDOW_COUNT) : 1;

    reg [PAIR_W-1:0]     bank_q;
    reg                  skip_q;
    reg [1:0]            plane_q;
    reg [WINDOW_AW-1:0]  last_window_q;
    reg [3:0]            last_lane_q;

    // Only the command capture registers consume this physical input branch.
    wire [PAIR_W-1:0] capture_bank;
    wire capture_skip, valid_rst;
    wire [1:0] capture_plane;
    wire [K_AW-1:0] capture_k_last;
`ifdef V2_BARE_L64_WRITE_BUFFERS
    // The first IA read still uses run_bank directly on the command edge.
    for (genvar cb=0; cb<PAIR_W; cb=cb+1) begin : g_bank_capture
        mm_tile_input_delay u_delay (.din(run_bank[cb]), .dout(capture_bank[cb]));
    end
    mm_tile_input_delay u_skip_capture (.din(skip_enable), .dout(capture_skip));
    mm_tile_input_delay u_valid_reset (.din(rst), .dout(valid_rst));
    for (genvar pb=0; pb<2; pb=pb+1) begin : g_plane_bit
        mm_tile_input_delay u_plane_buffer (.din(digit_plane[pb]), .dout(capture_plane[pb]));
    end
    for (genvar kb=0; kb<K_AW; kb=kb+1) begin : g_last_bit
        mm_tile_input_delay u_last_buffer (.din(k_last[kb]), .dout(capture_k_last[kb]));
    end
`else
    assign capture_bank = run_bank;
    assign capture_skip = skip_enable;
    assign valid_rst = rst;
    assign capture_plane = digit_plane;
    assign capture_k_last = k_last;
`endif

    // RAM outputs hold lookahead windows while the previous window issues.
    reg                  fetching_q;
    reg [WINDOW_AW-1:0]  fetch_window_q;
    reg                  s1_valid_q;
    reg [WINDOW_AW-1:0]  s1_window_q;
    reg                  pref_valid_q;
    reg [WINDOW_AW-1:0]  pref_window_q;
    wire                 pref_last = (pref_window_q == last_window_q);
    wire [15:0]          candidate_keep;
    wire [15:0]          tail_mask = 16'hffff >> (4'd15 - last_lane_q);
    wire [15:0]          pref_keep = candidate_keep & (pref_last ? tail_mask : 16'hffff);

    reg                  window_valid_q;
    reg                  window_last_q;
    reg [WINDOW_AW-1:0]  window_q;
    reg [15:0]           remaining_q;
    wire [3*P-1:0]       window_digit [0:WINDOW_SIZE-1];
    wire [P-1:0]         window_sign [0:WINDOW_SIZE-1];
    reg                  last_scheduled_q;

    wire [15:0] after_issue = remaining_q & (remaining_q - 16'd1);
    // Test whether issuing one K empties this window without waiting for
    // the 16-bit clear-lowest-set-bit carry chain on the BRAM enable path.
    function automatic multiple_set4(input [3:0] bits);
        multiple_set4 = (&bits[3:2]) || (&bits[1:0]) ||
                        ((|bits[3:2]) && (|bits[1:0]));
    endfunction
    wire [3:0] active_quads = {|remaining_q[15:12], |remaining_q[11:8],
                               |remaining_q[7:4],   |remaining_q[3:0]};
    wire [3:0] multiple_in_quad;
    for (genvar q=0; q<4; q=q+1) begin : g_window_count
        assign multiple_in_quad[q] = multiple_set4(remaining_q[4*q +: 4]);
    end
    wire        can_replace = !window_valid_q ||
                              !(multiple_set4(active_quads) || (|multiple_in_quad));
    wire        take_pref = pref_valid_q && can_replace;
    wire        s2_ready = !pref_valid_q || take_pref;
    wire        take_s1 = HALF_BUFFERS ? (s1_valid_q && s2_ready) : 1'b0;
    wire        s1_ready = !s1_valid_q || take_s1;
    wire        fetch_last = (fetch_window_q == last_window_q);
    wire        read_a = HALF_BUFFERS ? (start || (fetching_q && !fetch_last && s1_ready))
                                      : (start || (take_pref && !pref_last));
    localparam integer A_RAM_AW = HALF_BUFFERS ? 10 : WINDOW_AW;
    localparam integer A_DEPTH = HALF_BUFFERS ? 1024 : WINDOW_COUNT;
    localparam integer W_DEPTH = HALF_BUFFERS ? 4096 : K_MAX;
    wire [PAIR_W-1:0] read_cmd = start ? run_bank : bank_q;
    wire [WINDOW_AW-1:0] next_window = start ? '0
        : (HALF_BUFFERS ? (fetch_window_q + 1'b1) : (pref_window_q + 1'b1));
    wire [A_RAM_AW-1:0] write_a_window = A_RAM_AW'(act_addr >> 4);
    wire [A_RAM_AW-1:0] read_a_window;
    wire [A_BANK_W-1:0] read_a_bank;
    wire [W_ADDR_W-1:0] weight_base;
    if (HALF_BUFFERS) begin : g_half_address
        // {W ping/pong half, IA ping/pong half, W base in rows, IA base in 16-row windows}
        assign read_a_bank = read_cmd[22];
        assign read_a_window = read_cmd[9:0] + next_window;
        assign weight_base = bank_q[21:10];
    end else begin : g_slot_address
        assign read_a_bank = read_cmd[A_BANK_W-1:0];
        assign read_a_window = next_window;
        assign weight_base = '0;
    end

    // The first set bit names the next compressed address. Selecting within
    // a group of four keeps the priority operation local.
    function automatic [1:0] first_set4(input [3:0] bits);
        begin
            first_set4[1] = !(|bits[1:0]) && (|bits[3:2]);
            first_set4[0] = !bits[0] && (bits[1] || (!bits[2] && bits[3]));
        end
    endfunction
    wire [1:0] quad = first_set4(active_quads);
    wire [3:0] active_lanes = remaining_q[{quad, 2'b00} +: 4];
    wire [3:0] lane_index = {quad, first_set4(active_lanes)};
    wire [K_AW-1:0] weight_read_addr = K_AW'({window_q, lane_index});
    wire schedule = !rst && window_valid_q && (|remaining_q);

    // Address k is stored in stripe (k mod 16), row floor(k/16). Each
    // stripe has one independent write enable and a synchronous read port.
    // Narrow writes select one stripe using the low address bits. Wide writes
    // update all stripes at one aligned K base, K offset zero at the LSB.
    // Four adjacent stripes share the local BRAM bank/address wiring.
    localparam integer WRITE_BLOCKS = (WINDOW_SIZE+3)/4;
    localparam integer BLOCK_DATA_W = (IA_WINDOW_WRITE ? 4 : 1)*8*P;
    wire [BLOCK_DATA_W-1:0] ia_write_data [0:WRITE_BLOCKS-1];
    wire [A_RAM_AW+A_BANK_W-1:0] ia_write_row [0:WRITE_BLOCKS-1];
    wire [WRITE_BLOCKS-1:0] ia_write_enable;
    wire [A_RAM_AW+A_BANK_W-1:0] write_row = {act_bank, write_a_window};
    for (genvar block_id=0; block_id<WRITE_BLOCKS; block_id=block_id+1) begin : g_ia_data_block
        localparam integer DATA_BASE = IA_WINDOW_WRITE ? block_id*BLOCK_DATA_W : 0;
`ifdef V2_BARE_L64_WRITE_BUFFERS
        if (IA_WINDOW_WRITE) begin : g_window_enable
            // Four stripes per branch. Keep the original write edge while
            // providing a minimum data path to the RAMB36 ENARDEN pins.
            mm_tile_input_delay u_enable (.din(act_we), .dout(ia_write_enable[block_id]));
        end else begin : g_narrow_enable
            assign ia_write_enable[block_id] = act_we;
        end
        for (genvar b=0; b<BLOCK_DATA_W; b=b+1) begin : g_bit
            (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_data_buffer (
                .I0(act_data[DATA_BASE+b]), .O(ia_write_data[block_id][b])
            );
        end
        for (genvar b=0; b<A_RAM_AW+A_BANK_W; b=b+1) begin : g_row_bit
            (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_row_buffer (
                .I0(write_row[b]), .O(ia_write_row[block_id][b])
            );
        end
`else
        assign ia_write_enable[block_id] = act_we;
        assign ia_write_data[block_id] = act_data[DATA_BASE +: BLOCK_DATA_W];
        assign ia_write_row[block_id] = write_row;
`endif
    end

    genvar lane;
    genvar token;
    generate
        for (lane=0; lane<WINDOW_SIZE; lane=lane+1) begin : g_lane
            if (lane < K_MAX) begin : g_present
                localparam integer DATA_BIT = IA_WINDOW_WRITE ? (lane%4)*8*P : 0;
                wire [8*P-1:0] act_row;
                wire [P-1:0]   signs;
                wire [3*P-1:0] digits;
                wire [P-1:0]   nonzero;
                reg [3*P-1:0]  digit_q;
                reg [P-1:0]    sign_q;
                mm_tile_ram #(
                    .WIDTH(8*P), .K_MAX(A_DEPTH), .K_AW(A_RAM_AW),
                    .BANK_BITS(A_BANK_W), .OUT_REG(HALF_BUFFERS)
                ) u_mm_tile_ram_act (
                    .clk(clk),
                    .wr_en(ia_write_enable[lane/4] && (IA_WINDOW_WRITE || (4'(act_addr) == 4'(lane)))),
                    .wr_bank(ia_write_row[lane/4][A_RAM_AW +: A_BANK_W]),
                    .wr_addr(ia_write_row[lane/4][A_RAM_AW-1:0]),
                    .wr_data(ia_write_data[lane/4][DATA_BIT +: 8*P]),
                    .rd_en(read_a), .rd_bank(read_a_bank), .rd_addr(read_a_window),
                    .out_en(take_s1), .rd_data(act_row)
                );
                for (token=0; token<P; token=token+1) begin : g_token
                    wire [7:0] a = act_row[8*token +: 8];
                    wire [1:0] raw_digit = a[{plane_q, 1'b0} +: 2];
                    wire [1:0] magnitude = raw_digit ^ {2{a[7]}};
                    // For negative A8, abs(a) is ~a plus one. Apply that
                    // correction only to the LSB digit (which can become 4).
                    wire add_one = a[7] && (plane_q == 2'd0);
                    assign signs[token] = a[7];
                    assign digits[3*token +: 3] =
                        {1'b0, magnitude} + {2'b00, add_one};
                    assign nonzero[token] = (|magnitude) || add_one;
                end
                assign candidate_keep[lane] = !skip_q || (|nonzero);
                always @(posedge clk) begin
                    if (take_pref) begin
                        digit_q <= digits;
                        sign_q <= signs;
                    end
                end
                assign window_digit[lane] = digit_q;
                assign window_sign[lane] = sign_q;
            end else begin : g_absent
                assign candidate_keep[lane] = 1'b0;
                assign window_digit[lane] = '0;
                assign window_sign[lane] = '0;
            end
        end
    endgenerate

    wire [W_ADDR_W-1:0] read_row = weight_base + W_ADDR_W'(weight_read_addr);
    wire [W_BANK_W-1:0] read_half = bank_q[PAIR_W-1 -: W_BANK_W];
    wire issue_next, done_next;
    wire [3*P-1:0] digit_next;
    wire [P-1:0] sign_next;
    wire [1:0] plane_next;

    if (HALF_BUFFERS) begin : g_w_pipeline
        // Register the request and its PE payload together. An empty final
        // window still ends the command, independently of the issue valid.
        reg valid_q, done_q;
        reg [3*P-1:0] digit_q;
        reg [P-1:0] sign_q;
        reg [1:0] digit_plane_q;
        always @(posedge clk) begin
            valid_q <= schedule;
            done_q <= !valid_rst && last_scheduled_q;
            if (schedule) begin
                digit_q <= window_digit[lane_index];
                sign_q <= window_sign[lane_index];
                digit_plane_q <= plane_q;
            end
        end
        assign issue_next = valid_q;
        assign done_next = done_q;
        assign digit_next = digit_q;
        assign sign_next = sign_q;
        assign plane_next = digit_plane_q;

        // Each 32-channel slice receives a complete request every cycle.
        // Keep the local control copies distinct during synthesis.
        for (genvar g = 0; g < (C+31)/32; g = g+1) begin : g_weight_group
            localparam integer COLS = C-32*g < 32 ? C-32*g : 32;
            localparam integer WIDTH = 4*COLS;
            (* dont_touch = "true" *) reg [W_BANK_W+W_ADDR_W-1:0] wr_row_q, rd_row_q;
            (* dont_touch = "true" *) reg wr_en_q = 1'b0, rd_en_q = 1'b0;
            reg [WIDTH-1:0] data_q;

            // One local write bus per group. Buffer only the path from the
            // external ports to the existing write-stage registers.
            localparam integer WRITE_BITS = 1 + W_BANK_W + W_ADDR_W + WIDTH;
            wire [WRITE_BITS-1:0] write_inputs =
                {weight_we, weight_bank, weight_addr, weight_data[128*g +: WIDTH]};
            wire [WRITE_BITS-1:0] write_local;
`ifdef V2_BARE_L64_WRITE_BUFFERS
            for (genvar b=0; b<WRITE_BITS; b=b+1) begin : g_write_bit
                // The low WIDTH bits carry this group's W4 payload.
                // Address and bank have the same write-stage capture boundary.
                // Keep the high-fanout write enable on its shorter path.
                if (b < WIDTH) begin : g_write_data
                    mm_tile_input_delay u_delay (.din(write_inputs[b]), .dout(write_local[b]));
                end else if (b < WRITE_BITS-1) begin : g_write_row
                    mm_tile_input_delay u_delay (.din(write_inputs[b]), .dout(write_local[b]));
                end else begin : g_single
                    (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_write_buffer (
                        .I0(write_inputs[b]), .O(write_local[b])
                    );
                end
            end
`else
            assign write_local = write_inputs;
`endif
            wire write_enable = write_local[WRITE_BITS-1];
            always @(posedge clk) begin
                wr_en_q <= write_enable;
                rd_en_q <= schedule;
                if (write_enable) begin
                    wr_row_q <= write_local[WIDTH +: W_BANK_W+W_ADDR_W];
                    data_q <= write_local[WIDTH-1:0];
                end
                if (schedule)
                    rd_row_q <= {read_half, read_row};
            end
            v3_weight_ram_paged #(.WIDTH(WIDTH), .K_MAX(W_DEPTH), .K_AW(W_ADDR_W),
                          .BANK_BITS(W_BANK_W), .PAGES(4)) u_mm_tile_ram_weight (
                .clk(clk), .wr_en(wr_en_q), .wr_bank(wr_row_q[W_ADDR_W +: W_BANK_W]),
                .wr_addr(wr_row_q[W_ADDR_W-1:0]), .wr_data(data_q),
                .rd_en(rd_en_q), .rd_bank(rd_row_q[W_ADDR_W +: W_BANK_W]),
                .rd_addr(rd_row_q[W_ADDR_W-1:0]), .out_en(1'b1),
                .rd_data(issue_weight[128*g +: WIDTH])
            );
        end
    end else begin : g_w_direct
        assign issue_next = schedule;
        assign done_next = last_scheduled_q;
        assign digit_next = window_digit[lane_index];
        assign sign_next = window_sign[lane_index];
        assign plane_next = plane_q;
        mm_tile_ram #(.WIDTH(4*C), .K_MAX(W_DEPTH), .K_AW(W_ADDR_W), .BANK_BITS(W_BANK_W))
            u_mm_tile_ram_weight (
                .clk(clk),
                .wr_en(weight_we), .wr_bank(weight_bank),
                .wr_addr(weight_addr), .wr_data(weight_data),
                .rd_en(schedule), .rd_bank(read_half),
                .rd_addr(read_row), .out_en(1'b1), .rd_data(issue_weight)
            );
    end

    // One cycle per retained K; a completely empty window advances in one
    // slot with the W port disabled. Prefetch overlaps mask consumption.
    always @(posedge clk) begin
        if (valid_rst) begin
            fetching_q <= 1'b0;
            s1_valid_q <= 1'b0;
            pref_valid_q <= 1'b0;
            window_valid_q <= 1'b0;
            issue_valid <= 1'b0;
            last_scheduled_q <= 1'b0;
            frontend_done <= 1'b0;
        end else begin
            if (HALF_BUFFERS) begin
                if (start)
                    fetching_q <= 1'b1;
                else if (fetch_last)
                    fetching_q <= 1'b0;
                if (read_a || take_s1)
                    s1_valid_q <= read_a;
                if (take_s1 || take_pref)
                    pref_valid_q <= take_s1;
            end else begin
                fetching_q <= 1'b0;
                s1_valid_q <= 1'b0;
                if (read_a || take_pref)
                    pref_valid_q <= read_a;
            end
            if (can_replace)
                window_valid_q <= pref_valid_q;
            issue_valid <= issue_next;
            last_scheduled_q <= window_valid_q && window_last_q && can_replace;
            frontend_done <= done_next;
        end
    end

    always @(posedge clk) begin
        if (!rst) begin
            if (start) begin
                bank_q <= capture_bank;
                skip_q <= capture_skip;
                plane_q <= capture_plane;
                last_window_q <= WINDOW_AW'(capture_k_last >> 4);
                last_lane_q <= 4'(capture_k_last);
            end
            if (HALF_BUFFERS) begin
                if (read_a) begin
                    fetch_window_q <= next_window;
                    s1_window_q <= next_window;
                end
                if (take_s1)
                    pref_window_q <= s1_window_q;
            end else if (read_a) begin
                pref_window_q <= next_window;
            end
            if (take_pref) begin
                window_q <= pref_window_q;
                window_last_q <= pref_last;
                remaining_q <= pref_keep;
            end else if (schedule) begin
                remaining_q <= after_issue;
            end
            if (issue_next) begin
                issue_digit <= digit_next;
                issue_sign <= sign_next;
                issue_plane <= plane_next;
            end
        end
    end
`ifdef V2_ROW_ZERO_GATE
    generate
        for (genvar r_idx = 0; r_idx < P; r_idx = r_idx + 1) begin : g_issue_row_valid
            reg row_valid_q;
            always @(posedge clk) begin
                if (valid_rst)
                    row_valid_q <= 1'b0;
                else
                    row_valid_q <= issue_next && (|digit_next[3*r_idx +: 3]);
            end
            assign issue_row_valid[r_idx] = row_valid_q;
        end
        if (P >= 2) begin : g_issue_pair_ce
            for (genvar p_idx = 0; p_idx < P/2; p_idx = p_idx + 1) begin : g_pair_ce
                wire pair_nz_next = issue_next && (|digit_next[6*p_idx +: 6]);
                for (genvar rb_idx = 0; rb_idx < RB_COUNT; rb_idx = rb_idx + 1) begin : g_rb_ce
                    (* DONT_TOUCH = "yes" *) reg pair_ce_q;
                    always @(posedge clk) begin
                        if (valid_rst)
                            pair_ce_q <= 1'b0;
                        else
                            pair_ce_q <= pair_nz_next;
                    end
                    assign issue_pair_ce[p_idx*RB_COUNT + rb_idx] = pair_ce_q;
                end
            end
        end else begin : g_issue_pair_ce_single
            assign issue_pair_ce = '0;
        end
    endgenerate
`endif
endmodule

`ifdef V2_BARE_L64_WRITE_BUFFERS
// Combinational identity stages for the bare-core OOC input budget.
module mm_tile_input_delay #(parameter integer STAGES = 6) (input wire din, output wire dout);
    wire [STAGES:0] tap;
    assign tap[0] = din;
    for (genvar stage=0; stage<STAGES; stage=stage+1) begin : g_stage
        (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b10)) u_buffer (
            .I0(tap[stage]), .O(tap[stage+1])
        );
    end
    assign dout = tap[STAGES];
endmodule
`endif

`default_nettype wire
