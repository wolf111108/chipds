// ============================================================================
// File: v4_pe_array.sv                     Author: wolf111108
// Contact: github.com/wolf111108/chipds/issues; 2026-11-23; revision: git log.
// EN: One signed digit-by-W4 outer product per retained K. P is even (>=2); C >= 1.
//     E1 accepts, E5 commits. Single-lane reads take two edges. With vector drain,
//     each accepted bottom-row group shifts only its own columns down one row.
// 中文：每拍接收一个 BG，2×3 分组乘法后分平面累加。并行排出按组读取最底行，选中的列组逐次下移。
//     P 为偶数，C 为正整数；同步高电平复位，行与列的 0 号元素在最低位。
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
module v4_pe_array #(
    parameter integer P = 8,
    parameter integer C = 32,
    parameter integer DRAIN_LANES = 1,
    parameter bit LOCAL_E4_VALID = 0,
    parameter integer PLANE_W = 12,
`ifdef V2_ROW_ZERO_GATE
    parameter bit PRE_REG_PAIR_CE = 1'b0,
    localparam integer PAIR_COUNT = (P/2 > 0) ? (P/2) : 1,
    localparam integer RB_COUNT = (C + 2) / 3,
`endif
    localparam integer DRAIN_GROUPS = (C + DRAIN_LANES - 1) / DRAIN_LANES,
    localparam integer DRAIN_GROUP_W = (DRAIN_GROUPS > 1) ? $clog2(DRAIN_GROUPS) : 1,
    localparam integer ROW_W = (P > 1) ? $clog2(P) : 1,
    localparam integer COL_W = (C > 1) ? $clog2(C) : 1
) (
    input  wire                     clk,          // Rising edge.
    input  wire                     rst,          // Flush all in-flight valid bits.
    input  wire                     acc_clear,    // Idle pulse; clears local sums next edge.
    input  wire                     issue_valid,  // E1 accept; bubbles are legal.
    input  wire [3*P-1:0]           issue_digit,  // Unsigned magnitude digits in [0,4].
    input  wire [P-1:0]             issue_sign,   // 1 negates the matching row digit.
    input  wire [4*C-1:0]           issue_weight, // One signed INT4 per column.
`ifdef V2_ROW_ZERO_GATE
    input  wire [PAIR_COUNT*RB_COUNT-1:0] issue_pair_ce,
    input  wire [P-1:0]                   issue_row_valid,
`endif
`ifdef V2_ACC_SNAPSHOT
    input  wire                     snapshot,      // Copy the committed A plane into B.
`endif
    input  wire                     shift_reserve, // Schedule a shift for the following edge.
    input  wire [DRAIN_GROUP_W-1:0] reserve_group, // Group whose next bottom row has a FIFO slot.
    input  wire [DRAIN_GROUP_W-1:0] drain_group,  // Channel offset within each lane's block.
    output wire [PLANE_W*DRAIN_LANES-1:0] drain_sums,   // Combinational; lane 0 is the low word.
    output wire                     pipe_busy,    // Current input or an uncommitted beat.
    output wire                     retire,       // Sample on E5, when sums update.
    input  wire [ROW_W-1:0]         read_row,     // Valid row at first read edge.
    input  wire [COL_W-1:0]         read_col,     // Valid column at first read edge.
    output wire signed [31:0]       read_sum      // Its sum after the following edge.
);
    reg [3:0] valid_q;
    wire [PLANE_W-1:0] lane_sum [0:P-1][0:C-1];
    wire [C-1:0] column_shift [0:P/2-1];

    wire valid_rst;
`ifdef V2_BARE_L64_WRITE_BUFFERS
    v4_tile_input_delay u_valid_reset (.din(rst), .dout(valid_rst));
`else
    assign valid_rst = rst;
`endif
    always @(posedge clk) begin
        if (valid_rst)
            valid_q <= 4'b0;
        else
            valid_q <= {valid_q[2:0], issue_valid};
    end
    assign pipe_busy = issue_valid || (|valid_q);
    assign retire = !rst && valid_q[3];

    genvar pair_index, col_base, pair_row, group_index, offset, row_index, drain_lane, col;
    generate
        for (pair_index = 0; pair_index < P/2; pair_index = pair_index + 1) begin : g_pair
            // Local registered copy of the same reservation for each PE pair.
            for (genvar sc=0; sc<C; sc=sc+1) begin : g_pair_shift
                if (DRAIN_LANES>1) begin
                    (* keep="true", DONT_TOUCH="yes" *) v2_drain_enable_ff u_shift (
                        .clk(clk),
                        .enable_d(shift_reserve && reserve_group == DRAIN_GROUP_W'(sc % DRAIN_GROUPS)),
                        .enable_q(column_shift[pair_index][sc]));
                end else assign column_shift[pair_index][sc]=1'b0;
            end
            // One local snapshot and row-enable branch per three-column pack.
            localparam integer RESET_BLOCKS = (C+2)/3;
            wire [RESET_BLOCKS-1:0] cluster_clear;
            wire [RESET_BLOCKS-1:0] cluster_valid_e4;
`ifdef V2_ROW_ZERO_GATE
            wire [RESET_BLOCKS-1:0] cluster_ce_e1;
            wire [RESET_BLOCKS-1:0] cluster_ce_e2;
            wire [RESET_BLOCKS-1:0] cluster_ce_e3;
            wire [2*RESET_BLOCKS-1:0] cluster_row_ce_e4;
            wire [2*RESET_BLOCKS-1:0] cluster_row_ce_e5;
            wire [1:0] pair_row_v0 = PRE_REG_PAIR_CE
                ? issue_row_valid[2*pair_index +: 2]
                : {(!valid_rst && issue_valid && (|issue_digit[6*pair_index+3 +: 3])),
                   (!valid_rst && issue_valid && (|issue_digit[6*pair_index   +: 3]))};
`endif
`ifdef V2_ACC_SNAPSHOT
            wire [RESET_BLOCKS-1:0] cluster_snapshot;
`endif
            // The CE pipeline is idle until the first issue. Its reset can
            // arrive one cycle after the global FSM reset, before any issue.
            wire [(RESET_BLOCKS+3)/4-1:0] ce_rst;
            for (genvar b=0; b<(RESET_BLOCKS+3)/4; b=b+1) begin : g_ce_reset
                (* dont_touch = "true" *) reg local_rst = 1'b1;
                always @(posedge clk) local_rst <= valid_rst;
                assign ce_rst[b] = local_rst;
            end
            for (genvar rb=0; rb<RESET_BLOCKS; rb=rb+1) begin : g_reset_block
`ifdef V2_ROW_ZERO_GATE
                wire pair_ce_t0 = PRE_REG_PAIR_CE
                    ? issue_pair_ce[pair_index*RESET_BLOCKS + rb]
                    : (|pair_row_v0);
                (* DONT_TOUCH = "yes" *) reg pair_ce_t1, pair_ce_t2;
                (* DONT_TOUCH = "yes" *) reg [1:0] row_v_t1, row_v_t2, row_v_t3, row_v_t4;
                always @(posedge clk) begin
                    if (ce_rst[rb/4]) begin
                        pair_ce_t1 <= 1'b0;
                        pair_ce_t2 <= 1'b0;
                        row_v_t1   <= 2'b0;
                        row_v_t2   <= 2'b0;
                        row_v_t3   <= 2'b0;
                        row_v_t4   <= 2'b0;
                    end else begin
                        pair_ce_t1 <= pair_ce_t0;
                        pair_ce_t2 <= pair_ce_t1;
                        row_v_t1   <= pair_row_v0;
                        row_v_t2   <= row_v_t1;
                        row_v_t3   <= row_v_t2;
                        row_v_t4   <= row_v_t3;
                    end
                end
                assign cluster_ce_e1[rb] = pair_ce_t0;
                assign cluster_ce_e2[rb] = pair_ce_t1;
                assign cluster_ce_e3[rb] = pair_ce_t2;
                assign cluster_row_ce_e4[2*rb +: 2] = row_v_t3;
                assign cluster_row_ce_e5[2*rb +: 2] = row_v_t4;
`endif
`ifdef V2_ACC_SNAPSHOT
                (* DONT_TOUCH = "yes" *) reg snapshot_q;
                always @(posedge clk)
                    snapshot_q <= !valid_rst && snapshot;
                assign cluster_snapshot[rb] = snapshot_q;
`endif
`ifdef V2_ROW_ZERO_GATE
                assign cluster_valid_e4[rb] = 1'b0;
`else
                if (LOCAL_E4_VALID) begin : g_local_valid
                    // Replica of valid_q[3] at the same edge, for one pack.
                    (* DONT_TOUCH = "yes" *) reg valid_e4_q;
                    always @(posedge clk)
                        valid_e4_q <= !valid_rst && valid_q[2];
                    assign cluster_valid_e4[rb] = valid_e4_q;
                end else begin : g_shared_valid
                    assign cluster_valid_e4[rb] = valid_q[3];
                end
`endif
`ifdef V2_BARE_L64_WRITE_BUFFERS
                // The E5 clear sinks can land next to their reset driver.
                // Give each group a minimum-depth clear path.
                wire clear_rst;
                v4_tile_input_delay #(.STAGES(4)) u_clear_reset (.din(rst), .dout(clear_rst));
                assign cluster_clear[rb] = clear_rst || acc_clear;
`else
                assign cluster_clear[rb] = rst || acc_clear;
`endif
            end
            for (col_base = 0; col_base < C; col_base = col_base + 3) begin : g_pack
                localparam integer NC = (C - col_base < 3) ? C - col_base : 3;
                wire [2*NC*PLANE_W-1:0] local_sums, from_above;
                wire [NC-1:0] shift_col;
                for (offset = 0; offset < NC; offset = offset + 1) begin : g_col_enable
                    assign shift_col[offset] = column_shift[pair_index][col_base + offset];
                end
                v4_pe_cluster #(.NC(NC), .PLANE_W(PLANE_W)) u_cluster (
                    .clk(clk),
                    .acc_clear(cluster_clear[col_base/3]),
                    .valid_e4(cluster_valid_e4[col_base/3]),
`ifdef V2_ACC_SNAPSHOT
                    .shift_col({NC{1'b0}}), // A only clears or accumulates.
`else
                    .shift_col(shift_col),
`endif
                    .from_above(from_above),
                    .digit(issue_digit[6*pair_index +: 6]),
                    .act_neg(issue_sign[2*pair_index +: 2]),
                    .weight(issue_weight[4*col_base +: 4*NC]),
`ifdef V2_ROW_ZERO_GATE
                    .ce_e1(cluster_ce_e1[col_base/3]),
                    .ce_e2(cluster_ce_e2[col_base/3]),
                    .ce_e3(cluster_ce_e3[col_base/3]),
                    .row_ce_e4(cluster_row_ce_e4[2*(col_base/3) +: 2]),
                    .row_ce_e5(cluster_row_ce_e5[2*(col_base/3) +: 2]),
`endif
                    .sums(local_sums)
                );
                for (pair_row = 0; pair_row < 2; pair_row = pair_row + 1) begin : g_row_wire
                    for (offset = 0; offset < NC; offset = offset + 1) begin : g_col_wire
                        localparam integer ROW = 2*pair_index + pair_row;
                        localparam integer COL = col_base + offset;
                        localparam integer WORD = (pair_row*NC + offset)*PLANE_W;
`ifdef V2_ACC_SNAPSHOT
                        // No reset on B: snapshot initializes every bit before first reserve executes.
                        reg signed [PLANE_W-1:0] drain_q;
                        always @(posedge clk) begin
                            if (cluster_snapshot[col_base/3])
                                drain_q <= local_sums[WORD +: PLANE_W];
                            else if (shift_col[offset])
                                drain_q <= from_above[WORD +: PLANE_W];
                        end
                        assign lane_sum[ROW][COL] = drain_q;
`else
                        assign lane_sum[ROW][COL] = local_sums[WORD +: PLANE_W];
`endif
                        if (DRAIN_LANES > 1 && ROW > 0) begin : g_shift
                            assign from_above[WORD +: PLANE_W] = lane_sum[ROW-1][COL];
                        end else begin : g_zero
                            assign from_above[WORD +: PLANE_W] = '0;
                        end
                    end
                end
            end
        end
        if (DRAIN_LANES > 1) begin : g_vector_read
            // For C=256 and 32 lanes, each lane selects one of eight adjacent columns.
            for (drain_lane = 0; drain_lane < DRAIN_LANES; drain_lane = drain_lane + 1) begin : g_lane
                wire [PLANE_W-1:0] candidates [0:DRAIN_GROUPS-1];
                for (group_index = 0; group_index < DRAIN_GROUPS; group_index = group_index + 1) begin : g_group
                    localparam integer COL = drain_lane*DRAIN_GROUPS + group_index;
                    if (COL < C) begin : g_word
                        assign candidates[group_index] = lane_sum[P-1][COL];
                    end else begin : g_pad
                        assign candidates[group_index] = '0;
                    end
                end
                // Mirror row_drain.read_group beside the local column mux.
                (* dont_touch = "true" *) reg [DRAIN_GROUP_W-1:0] local_group;
                always @(posedge clk)
                    if (shift_reserve) local_group <= reserve_group;
                assign drain_sums[PLANE_W*drain_lane +: PLANE_W] = candidates[local_group];
            end
            assign read_sum = 32'b0;
        end else begin : g_scalar_read
            localparam integer GROUP_COLS = 32;
            localparam integer NUM_GROUPS = (C + GROUP_COLS - 1) / GROUP_COLS;
            localparam integer GROUP_W = (NUM_GROUPS > 1) ? $clog2(NUM_GROUPS) : 1;
            reg [ROW_W-1:0] read_row_q;
            reg [GROUP_W-1:0] read_group_q;
            reg [31:0] read_sum_q;
            wire [31:0] group_word [0:P-1][0:NUM_GROUPS-1];
            for (row_index = 0; row_index < P; row_index = row_index + 1) begin : g_row
                for (group_index = 0; group_index < NUM_GROUPS; group_index = group_index + 1) begin : g_group
                    localparam integer BASE = group_index * GROUP_COLS;
                    localparam integer WORDS = (C-BASE < GROUP_COLS) ? C-BASE : GROUP_COLS;
                    localparam integer SELECT_W = (WORDS > 1) ? $clog2(WORDS) : 1;
                    wire [31:0] candidates [0:WORDS-1];
                    reg [31:0] selected_q;
                    for (offset = 0; offset < WORDS; offset = offset + 1) begin : g_word
                        assign candidates[offset] = $signed(lane_sum[row_index][BASE+offset]);
                    end
                    always @(posedge clk)
                        selected_q <= candidates[read_col[SELECT_W-1:0]];
                    assign group_word[row_index][group_index] = selected_q;
                end
            end
            always @(posedge clk) begin
                read_row_q <= read_row;
                read_group_q <= read_col >> 5;
                read_sum_q <= group_word[read_row_q][read_group_q];
            end
            assign read_sum = read_sum_q;
            assign drain_sums = '0;
        end
    endgenerate
endmodule
`default_nettype wire
