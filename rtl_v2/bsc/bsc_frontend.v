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

module bsc_frontend (
    input  wire                        clk,
    input  wire                        rst,
    input  wire [`V2_CMD_W-1:0]        context,      // static
    input  wire                        start,        // event
    input  wire                        run_enable,   // level
    // ---- ACT 读写 ----------------------------------------------------
    output wire                        act_req_valid,
    input  wire                        act_req_ready,
    output wire [`V2_TILE_META_W-1:0]  act_req_payload,
    input  wire                        act_rsp_valid,
    output wire                        act_rsp_ready,
    input  wire [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] act_rsp_payload,
    // ---- 描述符 -------------------------------------------------------
    output wire                        desc_valid,
    input  wire                        desc_ready,
    output wire [`V2_DESC_W-1:0]       desc_payload,
    // ---- bank 释放与 lookup 转发 ---------------------------------------
    input  wire                        release_valid,
    input  wire [16:0]                 release_payload, // bank_id1@bit0 + tile_seq16@[16:1]
    input  wire                        lookup_bank,   // issue 侧输入，选择 ACTIVE bank
    input  wire [3:0]                  lookup_k,
    output wire [2*`V2_P-1:0]          lookup_bg,
    output wire [`V2_P-1:0]            lookup_sign,
    output wire                        frontend_idle
);
    localparam TMW = `V2_TILE_META_W;
    localparam [3:0] P_CONST = `V2_P;

    // ------------------------------------------------------------------
    // context 派生量（static；START 时锁存，job 内保持）
    // ------------------------------------------------------------------
    wire [15:0] ctx_job_id   = context[23:8];
    wire [3:0]  ctx_m_count  = context[91:88];
    wire [9:0]  ctx_k_count  = context[110:101];
    wire [4:0]  ctx_act_bits = {1'b0, context[114:111]};
    wire        ctx_skip     = context[123];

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
    reg [15:0] job_q;
    reg [2:0]  g_q;            // 数学位权 bg_index，由 G-1 递减
    reg [5:0]  seg_q;          // 当前 g 内的 K 段
    reg [15:0] seq_q;          // 下一个 tile_seq
    reg [15:0] remain_q;       // 尚未分配的计划项数
    reg [5:0]  seg_total_q;
    reg [9:0]  k_count_q;
    reg [3:0]  m_count_q;
    reg        skip_q;         // job static，透传给 bank
    reg [15:0] desc_seq_q;     // 下一个应输出的 tile_seq

    reg        cand_valid_q;
    reg        cand_bank_q;
    reg [TMW-1:0] cand_meta_q;

    // ---- 由计划游标生成当前 tile 的 tile_meta（02 §5 字段次序） --------
    wire [9:0]  plan_k_base = {seg_q, 4'h0};               // k_base = 16*seg
    wire [10:0] plan_rem_k  = {1'b0, k_count_q} - {1'b0, plan_k_base};
    wire [4:0]  plan_rem5   = plan_rem_k[4:0];
    wire [15:0] plan_k_mask = (plan_rem_k >= 11'd16) ? 16'hffff
                            : (16'hffff >> (5'd16 - plan_rem5));
    wire [3:0]  plan_tok_sh = (m_count_q == 4'd0) ? P_CONST
                                                  : (P_CONST - m_count_q);
    wire [`V2_P-1:0] plan_token_mask = {`V2_P{1'b1}} >> plan_tok_sh;
    wire        plan_final  = (g_q == 3'd0) && (seg_q == (seg_total_q - 6'd1));

    wire [TMW-1:0] plan_meta0 = {plan_final, plan_k_mask, plan_token_mask,
                                 plan_k_base, seg_q, g_q, 1'b0, seq_q, job_q};
    wire [TMW-1:0] plan_meta1 = {plan_final, plan_k_mask, plan_token_mask,
                                 plan_k_base, seg_q, g_q, 1'b1, seq_q, job_q};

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

    wire        cand_fire = cand_valid_q && act_req_ready;
    wire        reserve0  = cand_fire && (cand_bank_q == 1'b0);
    wire        reserve1  = cand_fire && (cand_bank_q == 1'b1);

    // 补位必须使用更新后的 free 集合：排除本沿刚 reserve 的 bank。
    wire        avail0 = bank0_free && !reserve0;
    wire        avail1 = bank1_free && !reserve1;
    wire        pick_valid = run_enable && (remain_q != 16'd0) &&
                             (avail0 || avail1);
    wire        pick_bank  = avail0 ? 1'b0 : 1'b1;

    // desc 只取下一个预期 tile_seq；先就绪的后续 bank 必须等待
    wire [15:0] desc_seq0 = bank0_desc[16 +: 16];
    wire [15:0] desc_seq1 = bank1_desc[16 +: 16];
    wire        sel0 = bank0_desc_valid && (desc_seq0 == desc_seq_q);
    wire        sel1 = bank1_desc_valid && (desc_seq1 == desc_seq_q);
    wire        desc_ready0 = desc_ready && sel0;
    wire        desc_ready1 = desc_ready && sel1;
    wire        desc_fire   = desc_valid && desc_ready;

    assign act_req_valid   = cand_valid_q;
    assign act_req_payload = cand_meta_q;

    // 按 bank_id 路由 ACT 响应；ready 由目标 bank 的 FETCH 状态给出
    assign act_rsp_ready = rsp_bank ? bank1_tile_ready : bank0_tile_ready;

    assign desc_valid   = sel0 | sel1;
    assign desc_payload = sel0 ? bank0_desc : bank1_desc;

    assign lookup_bg   = lookup_bank ? bank1_bg   : bank0_bg;
    assign lookup_sign = lookup_bank ? bank1_sign : bank0_sign;

    assign frontend_idle = (remain_q == 16'd0) && !cand_valid_q &&
                           bank0_free && bank1_free;

    bsc_prepare_bank u_bank0 (
        .clk          (clk),
        .rst          (rst),
        .reserve      (reserve0),
        .reserve_meta (cand_meta_q),
        .skip_enable  (skip_q),
        .tile_valid   (act_rsp_valid && !rsp_bank),
        .tile_ready   (bank0_tile_ready),
        .tile_payload (act_rsp_payload),
        .desc_valid   (bank0_desc_valid),
        .desc_ready   (desc_ready0),
        .desc_payload (bank0_desc),
        .release_i    (release_valid && !release_bank),
        .lookup_k     (lookup_k),
        .lookup_bg    (bank0_bg),
        .lookup_sign  (bank0_sign),
        .free         (bank0_free)
    );

    bsc_prepare_bank u_bank1 (
        .clk          (clk),
        .rst          (rst),
        .reserve      (reserve1),
        .reserve_meta (cand_meta_q),
        .skip_enable  (skip_q),
        .tile_valid   (act_rsp_valid && rsp_bank),
        .tile_ready   (bank1_tile_ready),
        .tile_payload (act_rsp_payload),
        .desc_valid   (bank1_desc_valid),
        .desc_ready   (desc_ready1),
        .desc_payload (bank1_desc),
        .release_i    (release_valid && release_bank),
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
            job_q        <= 16'd0;
            g_q          <= 3'd0;
            seg_q        <= 6'd0;
            seq_q        <= 16'd0;
            remain_q     <= 16'd0;
            seg_total_q  <= 6'd0;
            k_count_q    <= 10'd0;
            m_count_q    <= 4'd0;
            skip_q       <= 1'b0;
            desc_seq_q   <= 16'd0;
            cand_valid_q <= 1'b0;
            cand_bank_q  <= 1'b0;
            cand_meta_q  <= {TMW{1'b0}};
        end else if (start) begin
            job_q        <= ctx_job_id;
            m_count_q    <= ctx_m_count;
            k_count_q    <= ctx_k_count;
            skip_q       <= ctx_skip;
            seg_total_q  <= ctx_seg_count;
            g_q          <= (ctx_g_count[2:0] == 3'd0) ? 3'd0
                                                       : (ctx_g_count[2:0] - 3'd1);
            seg_q        <= 6'd0;
            seq_q        <= 16'd0;
            remain_q     <= ctx_total;
            desc_seq_q   <= 16'd0;
            cand_valid_q <= 1'b0;
            cand_bank_q  <= 1'b0;
            cand_meta_q  <= {TMW{1'b0}};
        end else begin
            // 候选请求：阻塞期间 bank_id 与全部 tag 保持不变；
            // 本沿 fire 后下一拍再补位，避免使用旧计划/旧 free 集合。
            if (cand_fire)
                cand_valid_q <= 1'b0;
            else if (!cand_valid_q && pick_valid) begin
                cand_valid_q <= 1'b1;
                cand_bank_q  <= pick_bank;
                cand_meta_q  <= pick_bank ? plan_meta1 : plan_meta0;
            end

            if (cand_fire) begin
                seq_q <= seq_q + 16'd1;
                if (remain_q > 16'd1) begin
                    remain_q <= remain_q - 16'd1;
                    if (seg_q == (seg_total_q - 6'd1)) begin
                        seg_q <= 6'd0;
                        g_q   <= g_q - 3'd1;
                    end else begin
                        seg_q <= seg_q + 6'd1;
                    end
                end else begin
                    remain_q <= 16'd0;
                end
            end

            if (desc_fire)
                desc_seq_q <= desc_seq_q + 16'd1;
        end
    end

`ifndef SYNTHESIS
    // 公共接口不变量；不是可恢复的外部错误，违反即为设计错误。
    always @(posedge clk) begin
        if (!rst) begin
            if (act_req_valid && (act_req_payload[32] !== cand_bank_q))
                $fatal(1, "bsc_frontend: ACT request bank tag mismatch");

            if (desc_valid && sel0 && sel1)
                $fatal(1, "bsc_frontend: two banks claim the same tile_seq");

            if (desc_fire && (desc_payload[16 +: 16] !== desc_seq_q))
                $fatal(1, "bsc_frontend: descriptor out of tile_seq order");

            if (release_valid && (release_seq !==
                 (release_bank ? bank1_desc[16 +: 16] : bank0_desc[16 +: 16])))
                $fatal(1, "bsc_frontend: release tile_seq does not match bank owner");
        end
    end
`endif

endmodule

`default_nettype wire
