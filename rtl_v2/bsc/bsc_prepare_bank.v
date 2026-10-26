// ============================================================================
// bsc_prepare_bank -- 单个 BSC 准备 bank
//
// 每个 bank 同时只持有一个 tile：
// FREE -> FETCH -> DETECT -> COMPACT -> READY -> ACTIVE -> FREE
//
// C1: 接收并锁存 tile。
// C2: 寄存 bsc_zero_mask 的结果。
// C3: 使用 C2 寄存的 keep/rank，寄存 bsc_addr_compact 的结果。
// ============================================================================
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"

module bsc_prepare_bank (
    input  wire                            clk,
    input  wire                            rst,

    input  wire                            reserve,
    input  wire [`V2_TILE_META_W-1:0]      reserve_meta,
    input  wire                            skip_enable,

    input  wire                            tile_valid,
    output wire                            tile_ready,
    input  wire [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0]
               tile_payload,

    output wire                            desc_valid,
    input  wire                            desc_ready,
    output wire [`V2_DESC_W-1:0]           desc_payload,

    input  wire                            release_i,
    input  wire [3:0]                      lookup_k,
    output wire [2*`V2_P-1:0]              lookup_bg,
    output wire [`V2_P-1:0]                lookup_sign,
    output wire                            free
);
    localparam integer META_W = `V2_TILE_META_W;

    localparam [2:0]
        S_FREE    = 3'd0,
        S_FETCH   = 3'd1,
        S_DETECT  = 3'd2,
        S_COMPACT = 3'd3,
        S_READY   = 3'd4,
        S_ACTIVE  = 3'd5;

    reg [2:0] state_q, state_d;

    reg [META_W-1:0]           reserved_meta_q;
    // C1 stores raw lanes; C2 replaces them with normalized/masked lanes.
    // The raw copy is dead after DETECT, so no second full tile is needed.
    reg [`V2_BG_BITS-1:0]      bg_q;
    reg [`V2_SIGN_BITS-1:0]    sign_q;
    reg                       skip_enable_q;
    reg [15:0]                keep_q;
    reg [79:0]                rank_q;
    reg [4:0]                 edn_q;
    reg [63:0]                addr_list_q;

    wire [META_W-1:0] tile_meta =
        tile_payload[0 +: META_W];

    wire [`V2_BG_BITS-1:0] tile_raw =
        tile_payload[META_W +: `V2_BG_BITS];

    wire [`V2_SIGN_BITS-1:0] tile_sign =
        tile_payload[META_W+`V2_BG_BITS +: `V2_SIGN_BITS];

    wire [`V2_BG_BITS-1:0]   zm_norm_bg;
    wire [`V2_SIGN_BITS-1:0] zm_sign;
    wire [15:0]              zm_keep;
    wire [79:0]              zm_rank;
    wire [4:0]               zm_edn;
    wire [63:0]              compact_addr;

    wire tile_fire = tile_valid && tile_ready;
    wire desc_fire = desc_valid && desc_ready;

    bsc_zero_mask u_zero_mask (
        .raw_bg        (bg_q),
        .sign          (sign_q),
        .token_mask    (reserved_meta_q[52 +: `V2_P]),
        .k_mask        (reserved_meta_q[52+`V2_P +: 16]),
        .bg_index      (reserved_meta_q[35:33]),
        .skip_enable   (skip_enable_q),
        .normalized_bg (zm_norm_bg),
        .masked_sign   (zm_sign),
        .keep          (zm_keep),
        .rank          (zm_rank),
        .edn           (zm_edn)
    );

    // C3 只从 C2 寄存器读取，避免形成 zero_mask -> addr_compact
    // 的同拍组合路径。
    bsc_addr_compact u_addr_compact (
        .keep      (keep_q),
        .rank      (rank_q),
        .addr_list (compact_addr)
    );

    always @(*) begin
        state_d = state_q;
        case (state_q)
            S_FREE:    if (reserve)    state_d = S_FETCH;
            S_FETCH:   if (tile_fire)  state_d = S_DETECT;
            S_DETECT:                  state_d = S_COMPACT;
            S_COMPACT:                 state_d = S_READY;
            S_READY:   if (desc_fire)  state_d = S_ACTIVE;
            S_ACTIVE:  if (release_i)  state_d = S_FREE;
            default:                   state_d = S_FREE;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            state_q         <= S_FREE;
            reserved_meta_q <= {META_W{1'b0}};
            bg_q            <= {`V2_BG_BITS{1'b0}};
            sign_q          <= {`V2_SIGN_BITS{1'b0}};
            skip_enable_q   <= 1'b0;
            keep_q          <= 16'd0;
            rank_q          <= 80'd0;
            edn_q           <= 5'd0;
            addr_list_q     <= 64'd0;
        end else begin
            state_q <= state_d;

            if (state_q == S_FREE && reserve)
                reserved_meta_q <= reserve_meta;

            if (tile_fire) begin
                bg_q          <= tile_raw;
                sign_q        <= tile_sign;
                skip_enable_q <= skip_enable;
            end

            if (state_q == S_DETECT) begin
                bg_q   <= zm_norm_bg;
                sign_q <= zm_sign;
                keep_q <= zm_keep;
                rank_q <= zm_rank;
                edn_q  <= zm_edn;
            end

            if (state_q == S_COMPACT)
                addr_list_q <= compact_addr;
        end
    end

    assign free         = !rst && (state_q == S_FREE);
    assign tile_ready   = !rst && (state_q == S_FETCH);
    assign desc_valid   = !rst && (state_q == S_READY);

    // Payload 低位到高位：meta、keep、edn、addr_list。
    assign desc_payload = {addr_list_q, edn_q, keep_q, reserved_meta_q};

    genvar t;
    generate
        for (t = 0; t < `V2_P; t = t + 1) begin : g_lookup
            // Select the constant token row before the dynamic K field;
            // this keeps packed indices explicitly unsigned and sized.
            wire [2*`V2_T-1:0] token_bg =
                bg_q[2*t*`V2_T +: 2*`V2_T];
            wire [`V2_T-1:0] token_sign =
                sign_q[t*`V2_T +: `V2_T];
            wire [1:0] selected_bg =
                token_bg[{lookup_k, 1'b0} +: 2];
            wire selected_sign = token_sign[lookup_k];

            assign lookup_bg[2*t +: 2] =
                (!rst && state_q == S_ACTIVE) ? selected_bg : 2'b00;
            assign lookup_sign[t] =
                (!rst && state_q == S_ACTIVE) ? selected_sign : 1'b0;
        end
    endgenerate

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!rst) begin
            if (reserve && state_q != S_FREE)
                $fatal(1, "bsc_prepare_bank: reserve outside FREE");

            if (tile_fire && tile_meta !== reserved_meta_q)
                $fatal(1, "bsc_prepare_bank: tile metadata does not match reservation");

            if (release_i && state_q != S_ACTIVE)
                $fatal(1, "bsc_prepare_bank: release outside ACTIVE");
        end
    end
`endif

endmodule

`default_nettype wire
