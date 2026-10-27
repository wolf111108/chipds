// =====================================================================
// File: bsc_frontend.v
// Author: Codex (OpenAI); project contact: github.com/wolf111108/chipds/issues
// Revision: RTL-STYLE 1.1 alignment; source history: git log -- rtl_v2/bsc/bsc_frontend.v
// Date: 2026-10-27
// Parameters: P=2/4/8 (default8), C=16..256 step16 (default256),
// USE_DSP48E1=0/1 (default0); fixed geometry: config_v2.vh.
// Function/clock/reset: see description below and docs/spec_v2/08_RTL_CONFORMANCE.md.
// Verification: docs/verification/TRACEABILITY.md; simulation code is SYNTHESIS-guarded.
// =====================================================================
// =====================================================================
// bsc_frontend -- 双 bank 调度、ACT 读仲裁与有序描述符输出
// Spec: docs/spec_v2/03_MODULES.md M03
//
// 产生 (g, seg, tile_seq): g 从 G-1 到 0, seg 从 0 到 S-1,
// tile_seq=(G-1-g)*S+seg 递增; desc 严格按 tile_seq 输出（EDN=0 也发）。
// 候选请求先入候选寄存器再置 act_req_valid; fire 后下一拍才补位，
// 且补位用当前 free 集合（已反映本沿 reserve），禁止重复分配同一 bank。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"

module bsc_frontend (
    // Core rising-edge clock; spec 08 timing budget.
    input  wire                            clk,
    // Synchronous active-high reset; cancels valid/ownership.
    input  wire                            rst,
    input  wire [`V2_CMD_W-1:0]            context_i,    // job static
    input  wire                            start,        // event
    input  wire                            run_enable,   // level
    // ---- ACT 读写 ----------------------------------------------------
    // Producer valid; holds with payload until ready or reset.
    output wire                            act_req_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    input  wire                            act_req_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M03 in 03_MODULES.md.
    output wire [`V2_TILE_META_W-1:0]      act_req_payload,
    // Producer valid; holds with payload until ready or reset.
    input  wire                            act_rsp_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    output wire                            act_rsp_ready,
    // Port semantics: docs/spec_v2/03_MODULES.md M03 and 02_PROTOCOLS.md.
    input  wire [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0]
                act_rsp_payload,
    // ---- 描述符 -------------------------------------------------------
    // Producer valid; holds with payload until ready or reset.
    output wire                            desc_valid,
    // Consumer acceptance; transfer occurs on valid && ready.
    input  wire                            desc_ready,
    // Packed LSB-first fields; docs/spec_v2/02_PROTOCOLS.md, M03 in 03_MODULES.md.
    output wire [`V2_DESC_W-1:0]           desc_payload,
    // ---- bank 释放与 lookup 转发 ---------------------------------------
    // Event strobe (no ready); spec 02 section 5.
    input  wire                            release_valid,
    input  wire [16:0]                     release_payload, // bank_id1@bit0 + tile_seq16@[16:1]
    input  wire                            lookup_bank,   // issue 侧输入，选择 ACTIVE bank
    // Combinational local K address 0..15; fixed under issue stall.
    input  wire [3:0]                      lookup_k,
    // Lookup: normalized 2bit BG per token, token0 at LSB.
    output wire [2*`V2_P-1:0]              lookup_bg,
    // Lookup: original sign per token, token0 at LSB.
    output wire [`V2_P-1:0]                lookup_sign,
    // Level: plan exhausted, no candidate, both banks FREE.
    output wire                            frontend_idle
);
    localparam integer META_W = `V2_TILE_META_W;
    localparam [3:0] P_CONST = `V2_P;

    // ------------------------------------------------------------------
    // context 派生量（static；START 时锁存，job 内保持）
    // ------------------------------------------------------------------
    wire [15:0] ctx_job_id   = context_i[23:8];
    wire [3:0]  ctx_m_count  = context_i[91:88];
    wire [9:0]  ctx_k_count  = context_i[110:101];
    wire [4:0]  ctx_act_bits = {1'b0, context_i[114:111]};
    wire        ctx_skip_enable = context_i[123];

    wire [3:0]  ctx_g_count   = ctx_act_bits[4:1];         // G = act_bits/2
    wire [10:0] ctx_k_p15     = {1'b0, ctx_k_count} + 11'd15;
    wire [5:0]  ctx_seg_count = ctx_k_p15[9:4];            // S = ceil(K/16)
    // 计划项数 G*S：G<=6，用移位累加，避免推断通用乘法器
    wire [15:0] ctx_seg16   = {10'd0, ctx_seg_count};
    wire [15:0] ctx_total   = (ctx_g_count[0] ? ctx_seg16                : 16'd0)
                            + (ctx_g_count[1] ? {ctx_seg16[14:0], 1'b0} : 16'd0)
                            + (ctx_g_count[2] ? {ctx_seg16[13:0], 2'b00} : 16'd0);

    // ------------------------------------------------------------------
    // 计划游标与候选请求寄存器
    // ------------------------------------------------------------------
    reg [15:0] job_id_q;
    reg [2:0]  bg_index_q;           // 数学位权，由 G-1 递减
    reg [5:0]  segment_q;            // 当前 BG 内的 K 段
    reg [15:0] tile_seq_q;           // 下一个请求的 tile_seq
    reg [15:0] remaining_tiles_q;    // 尚未接受的计划请求数
    reg [5:0]  segment_count_q;
    reg [9:0]  k_count_q;
    reg [3:0]  m_count_q;
    reg        skip_enable_q;        // job static，透传给 bank
    reg [15:0] expected_desc_seq_q;   // 下一个应输出的 descriptor 序号

    reg              candidate_valid_q;
    reg              candidate_bank_q;
    reg [META_W-1:0] candidate_meta_q;

    // ---- 由计划游标生成当前 tile 的 tile_meta（02 §5 字段次序） --------
    wire [9:0]  plan_k_base = {segment_q, 4'h0};               // k_base = 16*seg
    wire [10:0] plan_rem_k  = {1'b0, k_count_q} - {1'b0, plan_k_base};
    wire [4:0]  plan_rem5   = plan_rem_k[4:0];
    wire [15:0] plan_k_mask = (plan_rem_k >= 11'd16) ? 16'hffff
                            : (16'hffff >> (5'd16 - plan_rem5));
    wire [3:0]  plan_tok_sh = (m_count_q == 4'd0)
                            ? P_CONST : (P_CONST - m_count_q);
    wire [`V2_P-1:0] plan_token_mask = {`V2_P{1'b1}} >> plan_tok_sh;
    wire        plan_final = (bg_index_q == 3'd0)
                          && (segment_q == (segment_count_q - 6'd1));

    wire [META_W-1:0] plan_meta0 = {
        plan_final, plan_k_mask, plan_token_mask, plan_k_base,
        segment_q, bg_index_q, 1'b0, tile_seq_q, job_id_q
    };
    wire [META_W-1:0] plan_meta1 = {
        plan_final, plan_k_mask, plan_token_mask, plan_k_base,
        segment_q, bg_index_q, 1'b1, tile_seq_q, job_id_q
    };

    // ------------------------------------------------------------------
    // bank 端口与仲裁
    // ------------------------------------------------------------------
    wire               bank0_free, bank1_free;
    wire               bank0_tile_ready, bank1_tile_ready;
    wire               bank0_desc_valid, bank1_desc_valid;
    wire [`V2_DESC_W-1:0] bank0_desc, bank1_desc;
    wire [2*`V2_P-1:0] bank0_bg, bank1_bg;
    wire [`V2_P-1:0]   bank0_sign, bank1_sign;

    wire        rsp_bank     = act_rsp_payload[32];        // tile_meta.bank_id
    // 02 §5 字典为 LSB-first：bank_id 在 bit0，tile_seq 在 [16:1]
    wire        release_bank = release_payload[0];
    wire [15:0] release_seq  = release_payload[16:1];

    wire        bank_rst = rst || start;
    wire        act_req_fire = act_req_valid && act_req_ready;
    wire        reserve0  = act_req_fire && (candidate_bank_q == 1'b0);
    wire        reserve1  = act_req_fire && (candidate_bank_q == 1'b1);
    wire        tile_valid0 = act_rsp_valid && !rsp_bank;
    wire        tile_valid1 = act_rsp_valid && rsp_bank;
    wire        release0 = release_valid && !release_bank;
    wire        release1 = release_valid && release_bank;

    // Refill only when the candidate register is empty. The accepted request
    // has already made its bank FETCH on the previous edge, so the current
    // free set is sufficient and no downstream-ready path enters selection.
    wire        pick_valid = run_enable && (remaining_tiles_q != 16'd0)
                          && (bank0_free || bank1_free);
    wire        pick_bank = !bank0_free;

    // desc 只取下一个预期 tile_seq；先就绪的后续 bank 必须等待
    wire [15:0] desc_seq0 = bank0_desc[16 +: 16];
    wire [15:0] desc_seq1 = bank1_desc[16 +: 16];
    wire        sel0 = bank0_desc_valid && (desc_seq0 == expected_desc_seq_q);
    wire        sel1 = bank1_desc_valid && (desc_seq1 == expected_desc_seq_q);
    wire        desc_ready0 = desc_ready && sel0;
    wire        desc_ready1 = desc_ready && sel1;
    wire        desc_fire   = desc_valid && desc_ready;

    assign act_req_valid   = !rst && !start && candidate_valid_q;
    assign act_req_payload = candidate_meta_q;

    // 按 bank_id 路由 ACT 响应；ready 由目标 bank 的 FETCH 状态给出
    assign act_rsp_ready = !rst && !start && act_rsp_valid
                         && (rsp_bank ? bank1_tile_ready : bank0_tile_ready);

    assign desc_valid   = !rst && !start && (sel0 || sel1);
    assign desc_payload = sel0 ? bank0_desc : bank1_desc;

    assign lookup_bg   = lookup_bank ? bank1_bg   : bank0_bg;
    assign lookup_sign = lookup_bank ? bank1_sign : bank0_sign;

    assign frontend_idle = !rst && !start && (remaining_tiles_q == 16'd0)
                        && !candidate_valid_q && bank0_free && bank1_free;

    bsc_prepare_bank u_bsc_prepare_bank_0 (
        .clk          (clk),
        .rst          (bank_rst),
        .reserve      (reserve0),
        .reserve_meta (candidate_meta_q),
        .skip_enable  (skip_enable_q),
        .tile_valid   (tile_valid0),
        .tile_ready   (bank0_tile_ready),
        .tile_payload (act_rsp_payload),
        .desc_valid   (bank0_desc_valid),
        .desc_ready   (desc_ready0),
        .desc_payload (bank0_desc),
        .release_i    (release0),
        .lookup_k     (lookup_k),
        .lookup_bg    (bank0_bg),
        .lookup_sign  (bank0_sign),
        .free         (bank0_free)
    );

    bsc_prepare_bank u_bsc_prepare_bank_1 (
        .clk          (clk),
        .rst          (bank_rst),
        .reserve      (reserve1),
        .reserve_meta (candidate_meta_q),
        .skip_enable  (skip_enable_q),
        .tile_valid   (tile_valid1),
        .tile_ready   (bank1_tile_ready),
        .tile_payload (act_rsp_payload),
        .desc_valid   (bank1_desc_valid),
        .desc_ready   (desc_ready1),
        .desc_payload (bank1_desc),
        .release_i    (release1),
        .lookup_k     (lookup_k),
        .lookup_bg    (bank1_bg),
        .lookup_sign  (bank1_sign),
        .free         (bank1_free)
    );

    // ------------------------------------------------------------------
    // START 锁存 context 并清任务状态；fire 才推进游标与所有权
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            job_id_q            <= 16'd0;
            bg_index_q          <= 3'd0;
            segment_q           <= 6'd0;
            tile_seq_q          <= 16'd0;
            remaining_tiles_q   <= 16'd0;
            segment_count_q     <= 6'd0;
            k_count_q           <= 10'd0;
            m_count_q           <= 4'd0;
            skip_enable_q       <= 1'b0;
            expected_desc_seq_q <= 16'd0;
            candidate_valid_q  <= 1'b0;
            candidate_bank_q   <= 1'b0;
            candidate_meta_q   <= {META_W{1'b0}};
        end else if (start) begin
            job_id_q            <= ctx_job_id;
            m_count_q           <= ctx_m_count;
            k_count_q           <= ctx_k_count;
            skip_enable_q       <= ctx_skip_enable;
            segment_count_q     <= ctx_seg_count;
            bg_index_q          <= ctx_g_count[2:0] - 3'd1;
            segment_q           <= 6'd0;
            tile_seq_q          <= 16'd0;
            remaining_tiles_q   <= ctx_total;
            expected_desc_seq_q <= 16'd0;
            candidate_valid_q  <= 1'b0;
            candidate_bank_q   <= 1'b0;
            candidate_meta_q   <= {META_W{1'b0}};
        end else begin
            // 候选请求：阻塞期间 bank_id 与全部 tag 保持不变；
            // 本沿 fire 后下一拍再补位，避免使用旧计划/旧 free 集合。
            if (act_req_fire)
                candidate_valid_q <= 1'b0;
            else if (!candidate_valid_q && pick_valid) begin
                candidate_valid_q <= 1'b1;
                candidate_bank_q  <= pick_bank;
                candidate_meta_q  <= pick_bank ? plan_meta1 : plan_meta0;
            end

            if (act_req_fire) begin
                tile_seq_q <= tile_seq_q + 16'd1;
                if (remaining_tiles_q > 16'd1) begin
                    remaining_tiles_q <= remaining_tiles_q - 16'd1;
                    if (segment_q == (segment_count_q - 6'd1)) begin
                        segment_q  <= 6'd0;
                        bg_index_q <= bg_index_q - 3'd1;
                    end else begin
                        segment_q <= segment_q + 6'd1;
                    end
                end else begin
                    remaining_tiles_q <= 16'd0;
                end
            end

            if (desc_fire)
                expected_desc_seq_q <= expected_desc_seq_q + 16'd1;
        end
    end

`ifndef SYNTHESIS
    // 公共接口不变量；不是可恢复的外部错误，违反即为设计错误。
    always @(posedge clk) begin
        if (!rst && !start) begin
            if (act_req_valid && (act_req_payload[32] !== candidate_bank_q))
                $fatal(1, "bsc_frontend: ACT request bank tag mismatch");

            if (act_req_valid && !(candidate_bank_q ? bank1_free : bank0_free))
                $fatal(1, "bsc_frontend: request candidate does not own a FREE bank");

            if (act_req_fire && (remaining_tiles_q == 16'd0))
                $fatal(1, "bsc_frontend: ACT request after tile plan exhaustion");

            if (act_rsp_valid && !act_rsp_ready)
                $fatal(1, "bsc_frontend: ACT response without a pending bank reservation");

            if (desc_valid && sel0 && sel1)
                $fatal(1, "bsc_frontend: two banks claim the same tile_seq");

            if (desc_fire && (desc_payload[16 +: 16] !== expected_desc_seq_q))
                $fatal(1, "bsc_frontend: descriptor out of tile_seq order");

            if (release_valid && (release_seq !==
                 (release_bank ? bank1_desc[16 +: 16] : bank0_desc[16 +: 16])))
                $fatal(1, "bsc_frontend: release tile_seq does not match bank owner");
        end
    end
`endif

endmodule

`default_nettype wire
