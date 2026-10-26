// =====================================================================
// operand_store -- 操作数/参数图像存储与读写适配
// Spec: docs/spec_v2/03_MODULES.md M02；布局: 02_PROTOCOLS.md §2.1
//
// region 0 ACT_BG   tile 内 bit = 2*(t*T+k); tile 字节起点 =
//                  (g*SEG_MAX+seg)*(P*T*2/8)
// region 1 ACT_SIGN tile 内 bit = t*T+k; tile 字节起点 = seg*(P*T/8)
// region 2 WEIGHT   byte = k_abs*C + c（W4 用低 4bit）
// region 3 QPARAM   byte = 8*c; [31:0]=bias, [38:32]=exp, [63:39]=0
//
// baseline 读延迟 2 拍, 但端口是弹性请求/响应; 必须为不可停的 RAM
// 响应预留槽（act 2 / weight 4）; 读端口独立仲裁, 不允许 ACT 背压
// 破坏 WEIGHT 数据。RAM 内容不用 rst 清零, 只清请求/响应控制。
// 实现可分为 act_store / weight_store / quant_param_store + 两个响应 FIFO。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module operand_store (
    input  wire                      clk,
    input  wire                      rst,
    // ---- 装载 --------------------------------------------------------
    input  wire                      load_valid,
    output wire                      load_ready,     // 仅 load_enable 时为 1
    input  wire [`V2_LOAD_W_TOTAL-1:0] load_payload, // region/addr/data/strb
    output wire                      load_rsp_valid,
    input  wire                      load_rsp_ready,
    output reg  [`V2_LOAD_RSP_W-1:0] load_rsp_payload,
    input  wire                      load_enable,
    output wire                      load_idle,
    // ---- ACT tile 读写 -----------------------------------------------
    input  wire                      act_req_valid,
    output wire                      act_req_ready,
    input  wire [`V2_TILE_META_W-1:0] act_req_payload,
    output wire                      act_rsp_valid,
    input  wire                      act_rsp_ready,
    output reg  [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] act_rsp_payload,
    // ---- weight 行读写 -----------------------------------------------
    input  wire                      w_req_valid,
    output wire                      w_req_ready,
    input  wire [`V2_W_REQ_W-1:0]    w_req_payload,
    output wire                      w_rsp_valid,
    input  wire                      w_rsp_ready,
    output reg  [`V2_W_RSP_W-1:0]    w_rsp_payload,
    // ---- 参数表（static） ---------------------------------------------
    output wire [64*`V2_C-1:0]       qtable
);
    // ------------------------------------------------------------------
    // TODO(V2): 四个 region 的行为 RAM + 地址公式展开 + 响应 FIFO/tag 流水
    // ==================================================================
    // 实现依据 spec 03 M02 + 02 §2.1 布局。行为 RAM（核心仿真基线）。
    // ==================================================================
    // region 0/1 的尺寸按 bit 计算（每 128bit 一个装载字），
    // region 2/3 按 byte 计算（每 16 byte 一个装载字）。
    localparam ACT_BG_WORDS   = (`V2_G_MAX*`V2_SEG_MAX*`V2_PT*2 + 127)/128;  // 9216B -> 576
    localparam ACT_SIGN_WORDS = (`V2_SEG_MAX*`V2_PT + 127)/128;              // 768B  -> 48
    localparam WEIGHT_WORDS   = (`V2_K_MAX*`V2_C + 15)/16;                   // 196608B -> 12288
    localparam QPARAM_WORDS   = (8*`V2_C + 15)/16;                           // 2048B   -> 128

    reg [127:0] ram_act_bg   [0:ACT_BG_WORDS-1];
    reg [127:0] ram_act_sign [0:ACT_SIGN_WORDS-1];
    reg [127:0] ram_weight   [0:WEIGHT_WORDS-1];
    reg [127:0] ram_qparam   [0:QPARAM_WORDS-1];

    // 字段布局（实测与 UVM write_word 对齐）: strb[161:146],
    // data[145:18], addr[17:2], region[1:0]
    wire [1:0]  l_region = load_payload[1:0];
    wire [15:0] l_addr   = load_payload[17:2];
    wire [127:0] l_data  = load_payload[145:18];
    wire [15:0] l_strb   = load_payload[161:146];

    function [15:0] word_limit(input [1:0] region);
        word_limit = (region == 2'd0) ? ACT_BG_WORDS[15:0] :
                     (region == 2'd1) ? ACT_SIGN_WORDS[15:0] :
                     (region == 2'd2) ? WEIGHT_WORDS[15:0] :
                                        QPARAM_WORDS[15:0];
    endfunction

    wire addr_ok = (l_addr < word_limit(l_region));

    // ---- load 通道: 每 fire 恰一次响应 --------------------------------
    assign load_ready = load_enable && !load_rsp_valid;

    reg        load_rsp_v_q = 1'b0;
    reg [25:0] load_rsp_q;
    assign load_rsp_valid   = load_rsp_v_q;
    assign load_rsp_payload = load_rsp_q;

    integer b;
    reg [127:0] wr_word;
    always @(posedge clk) begin
        if (rst) begin
            load_rsp_v_q <= 1'b0;
        end else begin
            if (load_rsp_valid && load_rsp_ready)
                load_rsp_v_q <= 1'b0;
            if (load_valid && load_ready) begin
                load_rsp_v_q <= 1'b1;
                load_rsp_q   <= {addr_ok ? 8'd0 : 8'd1, l_addr, l_region};  // code[25:18], addr[17:2], region[1:0]
                if (addr_ok) begin
                    case (l_region)
                        2'd0: begin
                            wr_word = ram_act_bg[l_addr];
                            for (b = 0; b < 16; b = b + 1)
                                if (l_strb[b]) wr_word[8*b +: 8] = l_data[8*b +: 8];
                            ram_act_bg[l_addr] = wr_word;
                        end
                        2'd1: begin
                            wr_word = ram_act_sign[l_addr];
                            for (b = 0; b < 16; b = b + 1)
                                if (l_strb[b]) wr_word[8*b +: 8] = l_data[8*b +: 8];
                            ram_act_sign[l_addr] = wr_word;
                        end
                        2'd2: begin
                            wr_word = ram_weight[l_addr];
                            for (b = 0; b < 16; b = b + 1)
                                if (l_strb[b]) wr_word[8*b +: 8] = l_data[8*b +: 8];
                            ram_weight[l_addr] = wr_word;
                        end
                        default: begin
                            wr_word = ram_qparam[l_addr];
                            for (b = 0; b < 16; b = b + 1)
                                if (l_strb[b]) wr_word[8*b +: 8] = l_data[8*b +: 8];
                            ram_qparam[l_addr] = wr_word;
                        end
                    endcase
                end
            end
        end
    end

    assign load_idle = !load_rsp_valid;   // 无未完成响应

    // ---- qtable（static） ---------------------------------------------
    genvar qc;
    generate
        for (qc = 0; qc < `V2_C; qc = qc + 1) begin : qtbl
            assign qtable[64*qc +: 64] = ram_qparam[qc/2][64*(qc%2) +: 64];
        end
    endgenerate

    // ---- ACT 读: 2 槽深响应 FIFO（V2001: 平铺 reg 数组代替 struct） -----
    // 必须真正保存 2 项：act_cnt_q 允许两个在途请求，若只有单寄存器，
    // 第二个 fire 会覆盖尚未交付的第一项（tag/数据错配）。
    reg [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] act_fifo [0:1];
    reg [1:0] act_cnt_q = 2'd0;
    reg       act_head_q = 1'b0;

    assign act_req_ready = (act_cnt_q != 2'd2);

    // 读数据组装: tile 起点 = (g*SEG+seg)*(PT*2) bit
    wire [9:0] a_g   = act_req_payload[35:33];
    wire [5:0] a_seg = act_req_payload[41:36];
    wire [31:0] act_bit_base = (a_g*`V2_SEG_MAX + a_seg) * (`V2_PT*2);
    wire [31:0] sgn_bit_base = a_seg * `V2_PT;

    reg [`V2_BG_BITS-1:0]   rd_bg;
    reg [`V2_SIGN_BITS-1:0] rd_sign;
    integer ai;
    reg [31:0] absbit;
    always @(*) begin
        for (ai = 0; ai < `V2_PT; ai = ai + 1) begin
            absbit = act_bit_base + 2*ai;
            // 2bit BG 低位在前: mem[absbit] 是 LSB, mem[absbit+1] 是 MSB
            rd_bg[2*ai +: 2] = {
                ram_act_bg[absbit/128][(absbit%128)+1],
                ram_act_bg[absbit/128][absbit%128]
            };
            rd_sign[ai] = ram_act_sign[(sgn_bit_base+ai)/128][(sgn_bit_base+ai)%128];
        end
    end

    assign act_rsp_valid   = (act_cnt_q != 2'd0);
    assign act_rsp_payload = act_fifo[act_head_q];

    wire act_req_fire = act_req_valid && act_req_ready;
    wire act_rsp_fire = act_rsp_valid && act_rsp_ready;

    // fire 后写入 tail（= head + 在途数，模 2）；交付只走 head。
    // 由于 valid 取自寄存的计数，响应至少晚于请求一个时钟沿。
    always @(posedge clk) begin
        if (rst) begin
            act_cnt_q  <= 2'd0;
            act_head_q <= 1'b0;
        end else begin
            if (act_req_fire)
                act_fifo[act_head_q ^ act_cnt_q[0]]
                    <= {rd_sign, rd_bg, act_req_payload};

            if (act_rsp_fire)
                act_head_q <= ~act_head_q;

            case ({act_req_fire, act_rsp_fire})
                2'b10:   act_cnt_q <= act_cnt_q + 2'd1;
                2'b01:   act_cnt_q <= act_cnt_q - 2'd1;
                default: act_cnt_q <= act_cnt_q;
            endcase
        end
    end

    // ---- WEIGHT 读: 4 槽深环形 FIFO（V2001 平铺） -----------------------
    reg [8*`V2_C+46:0] w_fifo [0:3];    // {weight(8C), tag(47)}
    reg [2:0] w_cnt_q = 3'd0;
    reg [1:0] w_head_q = 2'd0, w_tail_q = 2'd0;

    assign w_req_ready = (w_cnt_q != 3'd4);

    wire [9:0] w_k = w_req_payload[46:37];
    wire [31:0] w_row_byte = w_k * `V2_C;

    reg [8*`V2_C-1:0] rd_row;
    integer wc;
    reg [31:0] wbyte;
    always @(*) begin
        for (wc = 0; wc < `V2_C; wc = wc + 1) begin
            wbyte = w_row_byte + wc;
            // weight 按 byte 寻址：每 16 byte 一个装载字，字内 8bit 对齐
            rd_row[8*wc +: 8] = ram_weight[wbyte/16][8*(wbyte%16) +: 8];
        end
    end

    wire w_req_fire = w_req_valid && w_req_ready;
    assign w_rsp_valid   = (w_cnt_q != 3'd0);
    assign w_rsp_payload = w_fifo[w_head_q];
    wire w_rsp_fire = w_rsp_valid && w_rsp_ready;

    always @(posedge clk) begin
        if (rst) begin
            w_cnt_q <= 3'd0; w_head_q <= 2'd0; w_tail_q <= 2'd0;
        end else begin
            if (w_req_fire) begin
                w_fifo[w_tail_q] <= {rd_row, w_req_payload[46:0]};
                w_tail_q <= w_tail_q + 2'd1;
            end
            if (w_rsp_fire)
                w_head_q <= w_head_q + 2'd1;
            case ({w_req_fire, w_rsp_fire})
                2'b10: w_cnt_q <= w_cnt_q + 3'd1;
                2'b01: w_cnt_q <= w_cnt_q - 3'd1;
                default: w_cnt_q <= w_cnt_q;
            endcase
        end
    end

endmodule

`default_nettype wire
