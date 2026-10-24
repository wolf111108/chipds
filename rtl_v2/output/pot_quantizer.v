// =====================================================================
// pot_quantizer -- PoT scale 量化器（bias33 -> PoT/RNE64 -> sat/format8）
// Spec: docs/spec_S2_busy/05_QUANTIZER.md（§5-§8 为实现合同）
//
// 三段弹性流水线:
//   S0: x = signed33(acc) + signed33(bias)
//   S1: z = RNE(x * 2^e)   e>=0 纯左移; e<0 guard/sticky 凑偶
//   S2: q = sat(z) 到 Q∈{4,8}; INT4 结果符号扩展为 signed8
// 数学: 先舍入后饱和; z 不截位; 所有中间量 signed64。
// 无 ce 端口; 背压由 S2_ready/S1_ready/S0_ready ready 链自治管理。
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module pot_quantizer (
    input  wire                 clk,
    input  wire                 rst,           // 同步高有效, 优先于所有握手
    // ---- 输入 -------------------------------------------------------
    input  wire                 in_valid,
    output wire                 in_ready,
    input  wire signed [31:0]   in_acc,
    input  wire signed [31:0]   in_bias,
    input  wire signed [6:0]    in_scale_exp,  // 合法 -31..31
    input  wire                 in_out_int4,   // 1=INT4, 0=INT8
    input  wire [81:0]          in_meta,
    // ---- 输出 -------------------------------------------------------
    output wire                 out_valid,
    input  wire                 out_ready,
    output reg  signed [7:0]    out_q,
    output reg                  out_saturated,
    output reg  [81:0]          out_meta
);
    // ---------------- S0/S1/S2 段寄存器 --------------------------------
    reg                 S0_busy, S1_busy, S2_busy;
    reg signed [32:0]   quant_result;                    // acc+bias, signed33
    reg signed [6:0]    shamt_exp;
    reg                 f0;                    // out_int4 格式
    reg [81:0]          m0;
    reg signed [63:0]   result_shift64_S2;                    // 未饱和, signed64
    reg                 f1;
    reg [81:0]          m1;
    // S2 输出直接驱动 out_q/out_saturated/out_meta（无需额外槽寄存器）

    // ---------------- ready 链（05 §7 递推，组合单向） ------------------
    wire S2_ready = !S2_busy || out_ready;
    wire S1_ready = !S1_busy || S2_ready;
    wire S0_ready = !S0_busy || S1_ready;
    assign in_ready  = !rst && S0_ready;
    assign out_valid = !rst && S2_busy;

    // ---------------- S1 组合: z = RNE(x * 2^e) ------------------------
    //  e >= 0: z = sign_ext_64(x) <<< e          （纯左移, 无舍入）
    //  e < 0 (n=-e): q_floor = x >>> n; guard = x[n-1]; sticky = OR(x[n-2:0])
    //                inc = guard && (sticky || q_floor[0]);  z = q_floor + inc
    // e 为 signed 7bit 且 |e|<=31: e[6]=1 ⟺ e<0

    wire signed [63:0] x_ext = {{31{quant_result[32]}}, quant_result};

    // ---- 右移路径 (e<0): n = -e, 1..31 ----
    wire [5:0] n_r = ~shamt_exp[5:0] + 6'd1;      // e<0 时 n_r = -e (6bit 回绕)

    wire signed [63:0] r1, r2, r3, r4, q_floor;
    assign r1      = n_r[0] ? (x_ext >>> 1)  : x_ext;
    assign r2      = n_r[1] ? (r1   >>> 2)  : r1;
    assign r3      = n_r[2] ? (r2   >>> 4)  : r2;
    assign r4      = n_r[3] ? (r3   >>> 8)  : r3;
    assign q_floor = n_r[4] ? (r4   >>> 16) : r4;

    // guard = x[n-1]（单 bit 变量索引）; sticky = |x[n-2:0]| 用前缀 OR 表
    wire guard = quant_result[n_r - 6'd1];        // 仅 e<0 路径使用
    wire [31:0] por;                              // por[k] = |x[k-1:0]|
    genvar pk;
    generate
        assign por[0] = 1'b0;
        for (pk = 1; pk < 32; pk = pk + 1) begin: prefix_or
            assign por[pk] = por[pk-1] | quant_result[pk-1];
        end
    endgenerate
    wire sticky  = por[n_r - 6'd1];               // n=1 -> por[0]=0 ✓
    wire rne_inc = guard && (sticky || q_floor[0]);

    // ---- 左移路径 (e>=0): 直接按 e[4:0] 桶形左移 ----
    wire signed [63:0] l1, l2, l3, l4, z_pos;
    assign l1    = shamt_exp[0] ? (x_ext <<< 1)  : x_ext;
    assign l2    = shamt_exp[1] ? (l1   <<< 2)  : l1;
    assign l3    = shamt_exp[2] ? (l2   <<< 4)  : l2;
    assign l4    = shamt_exp[3] ? (l3   <<< 8)  : l3;
    assign z_pos = shamt_exp[4] ? (l4   <<< 16) : l4;

    wire signed [63:0] result_shift64 = shamt_exp[6]
                              ? (q_floor + (rne_inc ? 64'sd1 : 64'sd0))
                              : z_pos;

    // ---------------- S2 组合: 饱和 + INT4 符号扩展 ---------------------
    // 先舍入后饱和: 用舍入后的 result_shift64_S2 判越界; 取到边界值不算饱和 (05 §2)
    localparam signed [63:0] LO8 = -64'sd128, HI8 = 64'sd127;
    localparam signed [63:0] LO4 = -64'sd8,   HI4 = 64'sd7;

    wire signed [63:0] sat_lo_b = f1 ? LO4 : LO8;
    wire signed [63:0] sat_hi_b = f1 ? HI4 : HI8;
    wire sat_hi = (result_shift64_S2 > sat_hi_b);
    wire sat_lo = (result_shift64_S2 < sat_lo_b);
    wire signed [63:0] result_sat = sat_hi ? sat_hi_b : (sat_lo ? sat_lo_b : result_shift64_S2);

    wire signed [7:0] result_sat_S3   = result_sat[7:0];   // INT4 时值域[-8,7], 8bit 位模式
                                               // 自动为符号扩展 (F8..07), 性质6 ✓
    wire              sat_next = sat_hi || sat_lo;

    // ---------------- 流水线更新（非阻塞, 处理供体段旧值） ---------------
    always @(posedge clk) begin
        if (rst) begin
            S0_busy <= 1'b0; S1_busy <= 1'b0; S2_busy <= 1'b0;
        end else begin
            // S2: 处理旧 S1 数据
            if (S2_ready) begin
                S2_busy <= S1_busy;
                if (S1_busy) begin
                    out_q         <= result_sat_S3;
                    out_saturated <= sat_next;
                    out_meta      <= m1;
                end
            end
            // S1: 处理旧 S0 数据
            if (S1_ready) begin
                S1_busy <= S0_busy;
                if (S0_busy) begin
                    result_shift64_S2 <= result_shift64;  // 供体为 S0 旧值 quant_result/shamt_exp
                    f1 <= f0;
                    m1 <= m0;
                end
            end
            // S0: 处理当前输入
            if (S0_ready) begin
                S0_busy <= in_valid;
                if (in_valid) begin
                    quant_result <= {in_acc[31], in_acc} + {in_bias[31], in_bias};
                    shamt_exp <= in_scale_exp;
                    f0 <= in_out_int4;
                    m0 <= in_meta;
                end
            end
        end
    end

    // ---------------- 仿真断言（translate_off） -------------------------
`ifndef SYNTHESIS
    always @(posedge clk) if (!rst && in_valid && in_ready)
        if (!(in_scale_exp >= -31 && in_scale_exp <= 31))
            $fatal(1, "pot_quantizer: illegal exponent %0d", in_scale_exp);
`endif

endmodule

`default_nettype wire
