// =====================================================================
// File: v3/rtl/v3_int8_out_buf_softmax.sv
// EN: 200-MHz Pipelined Ping-Pong Double-Buffered 20 KiB INT8 Output Buffer
//     (2 banks x 10 rows x 1,024 cols x 8-bit, 8 SDP RAMB36) + Softmax Bypass
//     + 16-lane Multiplier-Free Base-2 Integer Softmax.
//     Timing optimizations for 200 MHz closure:
//       - 2-stage pipelined balanced binary max-tree (64->8->REG->1, 3 levels/stage)
//       - Constant 256-entry ROM lookup table for 1/sum_q (0 combinational dividers)
//       - Balanced 4-level binary adder tree for 16-lane exp2 sum
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

module v3_int8_out_buf_softmax #(
    parameter integer P = 10,
    parameter integer C = 256,
    parameter integer LANES = 64,
    parameter integer SM_LANES = 16,
    parameter integer COL_TILES = 4,
    parameter integer ROW_W = (P > 1) ? $clog2(P) : 1,
    parameter integer GROUP_W = (C > LANES) ? $clog2((C + LANES - 1) / LANES) : 1,
    parameter integer COL_TILE_W = (COL_TILES > 1) ? $clog2(COL_TILES) : 1
) (
    input  wire                        clk,
    input  wire                        rst,

    input  wire [10:0]                 cfg_softmax_len,
    input  wire                        softmax_start,

    input  wire                        in_valid,
    output wire                        in_ready,
    input  wire [ROW_W-1:0]            in_row,
    input  wire [GROUP_W-1:0]          in_group,
    input  wire [COL_TILE_W-1:0]       in_col_tile,
    input  wire                        in_softmax_en,
    input  wire [LANES*8-1:0]          in_int8_vec,
    input  wire                        in_last,

    output wire                        bypass_valid,
    input  wire                        bypass_ready,
    output wire [ROW_W-1:0]            bypass_row,
    output wire [GROUP_W-1:0]          bypass_group,
    output wire [COL_TILE_W-1:0]       bypass_col_tile,
    output wire [LANES*8-1:0]          bypass_int8_vec,
    output wire                        bypass_last,

    output reg                         sm_out_valid,
    input  wire                        sm_out_ready,
    output reg  [ROW_W-1:0]            sm_out_row,
    output reg  [COL_TILE_W-1:0]       sm_out_col_tile,
    output reg  [GROUP_W-1:0]          sm_out_group,
    output reg  [1:0]                  sm_out_sub,
    output reg  [SM_LANES*8-1:0]       sm_out_int8_vec,
    output reg  [SM_LANES-1:0]         sm_out_mask,
    output reg                         sm_out_last,
    output reg                         sm_done
);
    localparam integer GROUPS = (C + LANES - 1) / LANES;
    localparam integer WORDS_PER_ROW = COL_TILES * GROUPS;
    localparam integer BANK_DEPTH = P * WORDS_PER_ROW;
    localparam integer BANK_AW = $clog2(BANK_DEPTH);
    localparam integer BUF_DEPTH = 2 * (1 << BANK_AW);
    localparam integer BUF_AW = BANK_AW + 1;

    localparam [3:0] ST_IDLE       = 4'd0,
                     ST_SUM_RD     = 4'd1,
                     ST_SUM_DLY    = 4'd2,
                     ST_SUM_ACC    = 4'd3,
                     ST_SUM_FLUSH1 = 4'd4,
                     ST_SUM_FLUSH2 = 4'd5,
                     ST_RECIP      = 4'd6,
                     ST_OUT_RD     = 4'd7,
                     ST_OUT_DLY    = 4'd8,
                     ST_OUT_EMIT   = 4'd9,
                     ST_OUT_LAST   = 4'd10;
    reg [3:0] st_q;
    reg       wr_bank_q;
    reg       rd_bank_q;

    // ---- Bypass path ----
    assign bypass_valid    = in_valid && !in_softmax_en;
    assign bypass_row      = in_row;
    assign bypass_group    = in_group;
    assign bypass_col_tile = in_col_tile;
    assign bypass_int8_vec = in_int8_vec;
    assign bypass_last     = in_last;

    wire sm_wr_ready = (st_q == ST_IDLE) || (wr_bank_q != rd_bank_q);
    assign in_ready = !rst && (in_softmax_en ? sm_wr_ready : bypass_ready);

    // ---- 20 KiB Ping-Pong INT8 Output Buffer (8 SDP RAMB36) ----
    (* ram_style = "block" *) reg [LANES*8-1:0] int8_mem [0:BUF_DEPTH-1];
    reg [LANES*8-1:0] rd_word_q;
    reg [LANES*8-1:0] rd_word_pipe_q;

    wire sm_wr_fire = in_valid && in_ready && in_softmax_en;
    wire [BANK_AW-1:0] wr_local = BANK_AW'(in_row * WORDS_PER_ROW + in_col_tile * GROUPS + in_group);
    wire [BUF_AW-1:0]  wr_addr  = {wr_bank_q, wr_local};

    // ---- 3-stage pipelined balanced binary max-tree (64 -> 16 -> REG -> 2 -> REG -> row_max_q) ----
    function automatic signed [7:0] max2(input signed [7:0] a, input signed [7:0] b);
        max2 = (a > b) ? a : b;
    endfunction

    // Stage A (2 levels): 64 -> 16 (mask invalid padding columns to -128)
    wire signed [7:0] m64 [0:63];
    wire signed [7:0] m32 [0:31];
    wire signed [7:0] m16 [0:15];
    genvar gi;
    generate
        for (gi = 0; gi < 64; gi = gi + 1) begin : g_m64
            wire [10:0] col_g = {in_col_tile, gi[5:0], in_group};
            wire        v_col = col_g < cfg_softmax_len;
            assign m64[gi] = v_col ? $signed(in_int8_vec[gi*8 +: 8]) : -8'sd128;
        end
        for (gi = 0; gi < 32; gi = gi + 1) begin : g_m32
            assign m32[gi] = max2(m64[2*gi], m64[2*gi + 1]);
        end
        for (gi = 0; gi < 16; gi = gi + 1) begin : g_m16
            assign m16[gi] = max2(m32[2*gi], m32[2*gi + 1]);
        end
    endgenerate

    // Pipeline stage 1: 16-way partial maxes
    reg              max_s1_valid_q;
    reg              max_s1_bank_q;
    reg [ROW_W-1:0]  max_s1_row_q;
    reg signed [7:0] max_s1_m16_q [0:15];

    // Stage B (3 levels): 16 -> 8 -> 4 -> 2
    wire signed [7:0] m8 [0:7];
    wire signed [7:0] m4 [0:3];
    wire signed [7:0] m2 [0:1];
    generate
        for (gi = 0; gi < 8; gi = gi + 1) begin : g_m8
            assign m8[gi] = max2(max_s1_m16_q[2*gi], max_s1_m16_q[2*gi + 1]);
        end
        for (gi = 0; gi < 4; gi = gi + 1) begin : g_m4
            assign m4[gi] = max2(m8[2*gi], m8[2*gi + 1]);
        end
        for (gi = 0; gi < 2; gi = gi + 1) begin : g_m2
            assign m2[gi] = max2(m4[2*gi], m4[2*gi + 1]);
        end
    endgenerate

    // Pipeline stage 2: 2-way partial maxes
    reg              max_s2_valid_q;
    reg              max_s2_bank_q;
    reg [ROW_W-1:0]  max_s2_row_q;
    reg signed [7:0] max_s2_m2_q [0:1];

    // Stage C (2 levels): 2 -> 1 -> compare with row_max_q
    wire signed [7:0] beat_max = max2(max_s2_m2_q[0], max_s2_m2_q[1]);

    reg signed [7:0] row_max_q [0:1][0:P-1];
    reg [P-1:0]      row_max_init_q [0:1];

    // ---- Constant 256-entry Reciprocal ROM (0 combinational dividers!) ----
    function automatic [21:0] recip_lut(input [7:0] idx);
        case (idx)
            8'd  0: recip_lut = 22'd4153424;
            8'd  1: recip_lut = 22'd4137294;
            8'd  2: recip_lut = 22'd4121289;
            8'd  3: recip_lut = 22'd4105407;
            8'd  4: recip_lut = 22'd4089648;
            8'd  5: recip_lut = 22'd4074008;
            8'd  6: recip_lut = 22'd4058488;
            8'd  7: recip_lut = 22'd4043086;
            8'd  8: recip_lut = 22'd4027800;
            8'd  9: recip_lut = 22'd4012630;
            8'd 10: recip_lut = 22'd3997573;
            8'd 11: recip_lut = 22'd3982629;
            8'd 12: recip_lut = 22'd3967796;
            8'd 13: recip_lut = 22'd3953073;
            8'd 14: recip_lut = 22'd3938459;
            8'd 15: recip_lut = 22'd3923953;
            8'd 16: recip_lut = 22'd3909553;
            8'd 17: recip_lut = 22'd3895259;
            8'd 18: recip_lut = 22'd3881068;
            8'd 19: recip_lut = 22'd3866981;
            8'd 20: recip_lut = 22'd3852995;
            8'd 21: recip_lut = 22'd3839111;
            8'd 22: recip_lut = 22'd3825326;
            8'd 23: recip_lut = 22'd3811639;
            8'd 24: recip_lut = 22'd3798051;
            8'd 25: recip_lut = 22'd3784558;
            8'd 26: recip_lut = 22'd3771162;
            8'd 27: recip_lut = 22'd3757860;
            8'd 28: recip_lut = 22'd3744651;
            8'd 29: recip_lut = 22'd3731535;
            8'd 30: recip_lut = 22'd3718510;
            8'd 31: recip_lut = 22'd3705576;
            8'd 32: recip_lut = 22'd3692732;
            8'd 33: recip_lut = 22'd3679977;
            8'd 34: recip_lut = 22'd3667309;
            8'd 35: recip_lut = 22'd3654728;
            8'd 36: recip_lut = 22'd3642233;
            8'd 37: recip_lut = 22'd3629824;
            8'd 38: recip_lut = 22'd3617498;
            8'd 39: recip_lut = 22'd3605256;
            8'd 40: recip_lut = 22'd3593097;
            8'd 41: recip_lut = 22'd3581019;
            8'd 42: recip_lut = 22'd3569022;
            8'd 43: recip_lut = 22'd3557106;
            8'd 44: recip_lut = 22'd3545269;
            8'd 45: recip_lut = 22'd3533510;
            8'd 46: recip_lut = 22'd3521829;
            8'd 47: recip_lut = 22'd3510225;
            8'd 48: recip_lut = 22'd3498697;
            8'd 49: recip_lut = 22'd3487245;
            8'd 50: recip_lut = 22'd3475867;
            8'd 51: recip_lut = 22'd3464563;
            8'd 52: recip_lut = 22'd3453333;
            8'd 53: recip_lut = 22'd3442175;
            8'd 54: recip_lut = 22'd3431089;
            8'd 55: recip_lut = 22'd3420075;
            8'd 56: recip_lut = 22'd3409130;
            8'd 57: recip_lut = 22'd3398256;
            8'd 58: recip_lut = 22'd3387451;
            8'd 59: recip_lut = 22'd3376714;
            8'd 60: recip_lut = 22'd3366045;
            8'd 61: recip_lut = 22'd3355443;
            8'd 62: recip_lut = 22'd3344908;
            8'd 63: recip_lut = 22'd3334439;
            8'd 64: recip_lut = 22'd3324035;
            8'd 65: recip_lut = 22'd3313696;
            8'd 66: recip_lut = 22'd3303421;
            8'd 67: recip_lut = 22'd3293209;
            8'd 68: recip_lut = 22'd3283061;
            8'd 69: recip_lut = 22'd3272975;
            8'd 70: recip_lut = 22'd3262950;
            8'd 71: recip_lut = 22'd3252987;
            8'd 72: recip_lut = 22'd3243084;
            8'd 73: recip_lut = 22'd3233242;
            8'd 74: recip_lut = 22'd3223459;
            8'd 75: recip_lut = 22'd3213735;
            8'd 76: recip_lut = 22'd3204070;
            8'd 77: recip_lut = 22'd3194462;
            8'd 78: recip_lut = 22'd3184912;
            8'd 79: recip_lut = 22'd3175419;
            8'd 80: recip_lut = 22'd3165983;
            8'd 81: recip_lut = 22'd3156602;
            8'd 82: recip_lut = 22'd3147277;
            8'd 83: recip_lut = 22'd3138007;
            8'd 84: recip_lut = 22'd3128791;
            8'd 85: recip_lut = 22'd3119629;
            8'd 86: recip_lut = 22'd3110520;
            8'd 87: recip_lut = 22'd3101465;
            8'd 88: recip_lut = 22'd3092462;
            8'd 89: recip_lut = 22'd3083511;
            8'd 90: recip_lut = 22'd3074612;
            8'd 91: recip_lut = 22'd3065765;
            8'd 92: recip_lut = 22'd3056968;
            8'd 93: recip_lut = 22'd3048221;
            8'd 94: recip_lut = 22'd3039524;
            8'd 95: recip_lut = 22'd3030877;
            8'd 96: recip_lut = 22'd3022279;
            8'd 97: recip_lut = 22'd3013729;
            8'd 98: recip_lut = 22'd3005228;
            8'd 99: recip_lut = 22'd2996774;
            8'd100: recip_lut = 22'd2988368;
            8'd101: recip_lut = 22'd2980009;
            8'd102: recip_lut = 22'd2971697;
            8'd103: recip_lut = 22'd2963430;
            8'd104: recip_lut = 22'd2955210;
            8'd105: recip_lut = 22'd2947035;
            8'd106: recip_lut = 22'd2938905;
            8'd107: recip_lut = 22'd2930820;
            8'd108: recip_lut = 22'd2922780;
            8'd109: recip_lut = 22'd2914783;
            8'd110: recip_lut = 22'd2906830;
            8'd111: recip_lut = 22'd2898920;
            8'd112: recip_lut = 22'd2891054;
            8'd113: recip_lut = 22'd2883229;
            8'd114: recip_lut = 22'd2875447;
            8'd115: recip_lut = 22'd2867707;
            8'd116: recip_lut = 22'd2860009;
            8'd117: recip_lut = 22'd2852351;
            8'd118: recip_lut = 22'd2844735;
            8'd119: recip_lut = 22'd2837159;
            8'd120: recip_lut = 22'd2829623;
            8'd121: recip_lut = 22'd2822128;
            8'd122: recip_lut = 22'd2814672;
            8'd123: recip_lut = 22'd2807255;
            8'd124: recip_lut = 22'd2799877;
            8'd125: recip_lut = 22'd2792538;
            8'd126: recip_lut = 22'd2785237;
            8'd127: recip_lut = 22'd2777974;
            8'd128: recip_lut = 22'd2770750;
            8'd129: recip_lut = 22'd2763562;
            8'd130: recip_lut = 22'd2756412;
            8'd131: recip_lut = 22'd2749299;
            8'd132: recip_lut = 22'd2742222;
            8'd133: recip_lut = 22'd2735182;
            8'd134: recip_lut = 22'd2728177;
            8'd135: recip_lut = 22'd2721209;
            8'd136: recip_lut = 22'd2714276;
            8'd137: recip_lut = 22'd2707378;
            8'd138: recip_lut = 22'd2700515;
            8'd139: recip_lut = 22'd2693687;
            8'd140: recip_lut = 22'd2686893;
            8'd141: recip_lut = 22'd2680134;
            8'd142: recip_lut = 22'd2673408;
            8'd143: recip_lut = 22'd2666716;
            8'd144: recip_lut = 22'd2660058;
            8'd145: recip_lut = 22'd2653433;
            8'd146: recip_lut = 22'd2646840;
            8'd147: recip_lut = 22'd2640281;
            8'd148: recip_lut = 22'd2633753;
            8'd149: recip_lut = 22'd2627258;
            8'd150: recip_lut = 22'd2620795;
            8'd151: recip_lut = 22'd2614364;
            8'd152: recip_lut = 22'd2607964;
            8'd153: recip_lut = 22'd2601595;
            8'd154: recip_lut = 22'd2595258;
            8'd155: recip_lut = 22'd2588951;
            8'd156: recip_lut = 22'd2582674;
            8'd157: recip_lut = 22'd2576429;
            8'd158: recip_lut = 22'd2570213;
            8'd159: recip_lut = 22'd2564027;
            8'd160: recip_lut = 22'd2557871;
            8'd161: recip_lut = 22'd2551744;
            8'd162: recip_lut = 22'd2545647;
            8'd163: recip_lut = 22'd2539579;
            8'd164: recip_lut = 22'd2533539;
            8'd165: recip_lut = 22'd2527528;
            8'd166: recip_lut = 22'd2521546;
            8'd167: recip_lut = 22'd2515592;
            8'd168: recip_lut = 22'd2509666;
            8'd169: recip_lut = 22'd2503768;
            8'd170: recip_lut = 22'd2497897;
            8'd171: recip_lut = 22'd2492054;
            8'd172: recip_lut = 22'd2486239;
            8'd173: recip_lut = 22'd2480450;
            8'd174: recip_lut = 22'd2474688;
            8'd175: recip_lut = 22'd2468953;
            8'd176: recip_lut = 22'd2463244;
            8'd177: recip_lut = 22'd2457562;
            8'd178: recip_lut = 22'd2451906;
            8'd179: recip_lut = 22'd2446276;
            8'd180: recip_lut = 22'd2440672;
            8'd181: recip_lut = 22'd2435093;
            8'd182: recip_lut = 22'd2429540;
            8'd183: recip_lut = 22'd2424012;
            8'd184: recip_lut = 22'd2418509;
            8'd185: recip_lut = 22'd2413031;
            8'd186: recip_lut = 22'd2407578;
            8'd187: recip_lut = 22'd2402149;
            8'd188: recip_lut = 22'd2396745;
            8'd189: recip_lut = 22'd2391365;
            8'd190: recip_lut = 22'd2386009;
            8'd191: recip_lut = 22'd2380678;
            8'd192: recip_lut = 22'd2375369;
            8'd193: recip_lut = 22'd2370085;
            8'd194: recip_lut = 22'd2364824;
            8'd195: recip_lut = 22'd2359586;
            8'd196: recip_lut = 22'd2354372;
            8'd197: recip_lut = 22'd2349180;
            8'd198: recip_lut = 22'd2344011;
            8'd199: recip_lut = 22'd2338865;
            8'd200: recip_lut = 22'd2333742;
            8'd201: recip_lut = 22'd2328641;
            8'd202: recip_lut = 22'd2323562;
            8'd203: recip_lut = 22'd2318505;
            8'd204: recip_lut = 22'd2313471;
            8'd205: recip_lut = 22'd2308458;
            8'd206: recip_lut = 22'd2303466;
            8'd207: recip_lut = 22'd2298497;
            8'd208: recip_lut = 22'd2293548;
            8'd209: recip_lut = 22'd2288621;
            8'd210: recip_lut = 22'd2283715;
            8'd211: recip_lut = 22'd2278830;
            8'd212: recip_lut = 22'd2273966;
            8'd213: recip_lut = 22'd2269123;
            8'd214: recip_lut = 22'd2264300;
            8'd215: recip_lut = 22'd2259498;
            8'd216: recip_lut = 22'd2254716;
            8'd217: recip_lut = 22'd2249954;
            8'd218: recip_lut = 22'd2245212;
            8'd219: recip_lut = 22'd2240490;
            8'd220: recip_lut = 22'd2235788;
            8'd221: recip_lut = 22'd2231106;
            8'd222: recip_lut = 22'd2226444;
            8'd223: recip_lut = 22'd2221800;
            8'd224: recip_lut = 22'd2217176;
            8'd225: recip_lut = 22'd2212572;
            8'd226: recip_lut = 22'd2207986;
            8'd227: recip_lut = 22'd2203419;
            8'd228: recip_lut = 22'd2198871;
            8'd229: recip_lut = 22'd2194342;
            8'd230: recip_lut = 22'd2189832;
            8'd231: recip_lut = 22'd2185340;
            8'd232: recip_lut = 22'd2180866;
            8'd233: recip_lut = 22'd2176411;
            8'd234: recip_lut = 22'd2171974;
            8'd235: recip_lut = 22'd2167555;
            8'd236: recip_lut = 22'd2163154;
            8'd237: recip_lut = 22'd2158770;
            8'd238: recip_lut = 22'd2154405;
            8'd239: recip_lut = 22'd2150057;
            8'd240: recip_lut = 22'd2145727;
            8'd241: recip_lut = 22'd2141413;
            8'd242: recip_lut = 22'd2137118;
            8'd243: recip_lut = 22'd2132839;
            8'd244: recip_lut = 22'd2128578;
            8'd245: recip_lut = 22'd2124333;
            8'd246: recip_lut = 22'd2120106;
            8'd247: recip_lut = 22'd2115895;
            8'd248: recip_lut = 22'd2111701;
            8'd249: recip_lut = 22'd2107524;
            8'd250: recip_lut = 22'd2103363;
            8'd251: recip_lut = 22'd2099218;
            8'd252: recip_lut = 22'd2095090;
            8'd253: recip_lut = 22'd2090978;
            8'd254: recip_lut = 22'd2086882;
            8'd255: recip_lut = 22'd2082802;
            default: recip_lut = 22'd2082816;
        endcase
    endfunction

    function automatic [4:0] find_msb(input [25:0] val);
        integer b;
        begin
            find_msb = 5'd15;
            for (b = 15; b <= 25; b = b + 1) begin
                if (val[b])
                    find_msb = b[4:0];
            end
        end
    endfunction

    // ---- Softmax FSM state ----
    reg [ROW_W-1:0]   sm_row_q;
    reg [3:0]         sm_word_q;
    reg [1:0]         sm_sub_q;
    reg [25:0]        sum_q;
    reg [21:0]        recip_q;
    reg [4:0]         msb_q;
    reg [10:0]        len_q;

    wire [COL_TILE_W-1:0] cur_ct   = sm_word_q[3:2];
    wire [GROUP_W-1:0]    cur_grp  = sm_word_q[1:0];
    wire [BANK_AW-1:0]    rd_local = BANK_AW'(sm_row_q * WORDS_PER_ROW + sm_word_q);
    wire [BUF_AW-1:0]     rd_addr  = {rd_bank_q, rd_local};
    reg  signed [7:0]     cur_rmax_q;
    wire signed [7:0]     cur_rmax = cur_rmax_q;

    wire [SM_LANES*8-1:0] sub_vec = rd_word_pipe_q[sm_sub_q * (SM_LANES*8) +: (SM_LANES*8)];

    // Pass 2: 3-stage pipelined balanced binary adder tree (16 -> REG -> 4 -> REG -> 1 -> sum_q)
    // Splits the 14-level sm_sub_q -> e4_q path (4.87 ns) into 3.1 ns + 1.8 ns + 2.5 ns for clean 200 MHz closure.
    wire [15:0] e16 [0:15];
    reg  [15:0] e16_q [0:15];
    reg         e16_valid_q;
    wire [16:0] e8  [0:7];
    wire [17:0] e4  [0:3];
    reg  [17:0] e4_q [0:3];
    reg         e4_valid_q;
    wire [18:0] e2_s2 [0:1];
    wire [19:0] sub_exp_sum_s2;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : g_e16
            wire [10:0] col_g = {cur_ct, sm_sub_q, gi[3:0], cur_grp};
            wire        v_col = col_g < len_q;
            wire signed [8:0] diff = $signed({cur_rmax[7], cur_rmax})
                                   - $signed({sub_vec[gi*8+7], sub_vec[gi*8 +: 8]});
            assign e16[gi] = (v_col && (diff <= 9'sd15)) ? (16'd32768 >> diff[3:0]) : 16'd0;
        end
        for (gi = 0; gi < 8; gi = gi + 1) begin : g_e8
            assign e8[gi] = {1'b0, e16_q[2*gi]} + {1'b0, e16_q[2*gi + 1]};
        end
        for (gi = 0; gi < 4; gi = gi + 1) begin : g_e4
            assign e4[gi] = {1'b0, e8[2*gi]} + {1'b0, e8[2*gi + 1]};
        end
    endgenerate
    assign e2_s2[0]       = {1'b0, e4_q[0]} + {1'b0, e4_q[1]};
    assign e2_s2[1]       = {1'b0, e4_q[2]} + {1'b0, e4_q[3]};
    assign sub_exp_sum_s2 = {1'b0, e2_s2[0]} + {1'b0, e2_s2[1]};

    // Pass 3: 16-lane multiplier-free narrow 8-bit shift-only normalization -> signed INT8 [0..127]
    // Exact equivalence: sh = msb_q + diff >= 15 (since msb_q >= 15), so
    // floor((recip_q + 2^(sh-1)) / 2^sh) == floor(((recip_q[21:14] >> (sh-15)) + 1) / 2).
    reg [SM_LANES*8-1:0] norm_vec;
    reg [SM_LANES-1:0]   norm_mask;
    integer ok;
    always @(*) begin
        norm_vec = '0;
        norm_mask = '0;
        for (ok = 0; ok < SM_LANES; ok = ok + 1) begin
            reg [10:0] col_g;
            col_g = {cur_ct, sm_sub_q, ok[3:0], cur_grp};
            if (col_g < len_q) begin
                reg signed [8:0] diff;
                reg [5:0] sh;
                reg [7:0] pre;
                reg [7:0] qval;
                norm_mask[ok] = 1'b1;
                diff = $signed({cur_rmax[7], cur_rmax})
                     - $signed({sub_vec[ok*8+7], sub_vec[ok*8 +: 8]});
                if (diff > 9'sd15) begin
                    norm_vec[ok*8 +: 8] = 8'd0;
                end else begin
                    sh = {1'b0, msb_q} + {2'b0, diff[3:0]};
                    if (sh >= 6'd23) begin
                        norm_vec[ok*8 +: 8] = 8'd0;
                    end else begin
                        pre  = recip_q[21:14] >> (sh - 6'd15);
                        qval = ({1'b0, pre} + 9'd1) >> 1;
                        norm_vec[ok*8 +: 8] = (qval > 8'd127) ? 8'd127 : qval;
                    end
                end
            end
        end
    end

    integer b_i, r_i, m_i;
    always @(posedge clk) begin
        if (rst) begin
            st_q <= ST_IDLE;
            wr_bank_q <= 1'b0;
            rd_bank_q <= 1'b0;
            max_s1_valid_q <= 1'b0;
            max_s1_bank_q <= 1'b0;
            max_s1_row_q <= '0;
            for (m_i = 0; m_i < 16; m_i = m_i + 1)
                max_s1_m16_q[m_i] <= -8'sd128;
            max_s2_valid_q <= 1'b0;
            max_s2_bank_q <= 1'b0;
            max_s2_row_q <= '0;
            max_s2_m2_q[0] <= -8'sd128;
            max_s2_m2_q[1] <= -8'sd128;
            for (b_i = 0; b_i < 2; b_i = b_i + 1) begin
                row_max_init_q[b_i] <= '0;
                for (r_i = 0; r_i < P; r_i = r_i + 1)
                    row_max_q[b_i][r_i] <= -8'sd128;
            end
            sm_out_valid <= 1'b0;
            sm_done <= 1'b0;
            sm_row_q <= '0;
            sm_word_q <= '0;
            sm_sub_q <= '0;
            sum_q <= '0;
            e16_valid_q <= 1'b0;
            for (m_i = 0; m_i < 16; m_i = m_i + 1)
                e16_q[m_i] <= '0;
            e4_valid_q <= 1'b0;
            for (m_i = 0; m_i < 4; m_i = m_i + 1)
                e4_q[m_i] <= '0;
            recip_q <= '0;
            msb_q <= 5'd15;
            len_q <= 11'd1024;
            cur_rmax_q <= -8'sd128;
        end else begin
            sm_done <= 1'b0;

            // Stage A: BRAM write + capture 16-way partial maxes
            max_s1_valid_q <= sm_wr_fire;
            if (sm_wr_fire) begin
                int8_mem[wr_addr] <= in_int8_vec;
                max_s1_bank_q <= wr_bank_q;
                max_s1_row_q  <= in_row;
                for (m_i = 0; m_i < 16; m_i = m_i + 1)
                    max_s1_m16_q[m_i] <= m16[m_i];
            end

            // Stage B: 16 -> 2 partial maxes
            max_s2_valid_q <= max_s1_valid_q;
            if (max_s1_valid_q) begin
                max_s2_bank_q  <= max_s1_bank_q;
                max_s2_row_q   <= max_s1_row_q;
                max_s2_m2_q[0] <= m2[0];
                max_s2_m2_q[1] <= m2[1];
            end

            // Stage C: 2 -> 1 max & update row_max_q[bank][row]
            if (max_s2_valid_q) begin
                if (!row_max_init_q[max_s2_bank_q][max_s2_row_q] ||
                    (beat_max > row_max_q[max_s2_bank_q][max_s2_row_q]))
                    row_max_q[max_s2_bank_q][max_s2_row_q] <= beat_max;
                row_max_init_q[max_s2_bank_q][max_s2_row_q] <= 1'b1;
            end

            // Pass 2 pipeline stage 2 (e16_q -> e4_q) & stage 3 (e4_q -> sum_q)
            e4_valid_q <= e16_valid_q;
            if (e16_valid_q) begin
                for (m_i = 0; m_i < 4; m_i = m_i + 1)
                    e4_q[m_i] <= e4[m_i];
            end
            if (e4_valid_q) begin
                sum_q <= sum_q + {6'd0, sub_exp_sum_s2};
            end
            e16_valid_q <= 1'b0;

            case (st_q)
                ST_IDLE: begin
                    sm_out_valid <= 1'b0;
                    if (softmax_start) begin
                        rd_bank_q <= wr_bank_q;
                        wr_bank_q <= ~wr_bank_q;
                        row_max_init_q[~wr_bank_q] <= '0;
                        len_q <= cfg_softmax_len;
                        sm_row_q <= '0;
                        sm_word_q <= '0;
                        sm_sub_q <= '0;
                        sum_q <= '0;
                        st_q <= ST_SUM_RD;
                    end
                end

                ST_SUM_RD: begin
                    if (!sm_out_valid || sm_out_ready) begin
                        sm_out_valid <= 1'b0;
                        rd_word_q <= int8_mem[rd_addr];
                        sm_sub_q <= 2'd0;
                        st_q <= ST_SUM_DLY;
                    end
                end

                ST_SUM_DLY: begin
                    rd_word_pipe_q <= rd_word_q;
                    cur_rmax_q     <= row_max_q[rd_bank_q][sm_row_q];
                    st_q <= ST_SUM_ACC;
                end

                ST_SUM_ACC: begin
                    for (m_i = 0; m_i < 16; m_i = m_i + 1)
                        e16_q[m_i] <= e16[m_i];
                    e16_valid_q <= 1'b1;
                    if (sm_sub_q == 2'd3) begin
                        if (sm_word_q == WORDS_PER_ROW - 1) begin
                            st_q <= ST_SUM_FLUSH1;
                        end else begin
                            sm_word_q <= sm_word_q + 4'd1;
                            st_q <= ST_SUM_RD;
                        end
                    end else begin
                        sm_sub_q <= sm_sub_q + 2'd1;
                    end
                end

                ST_SUM_FLUSH1: begin
                    // Last e16_q advances into e4_q on this clock edge
                    st_q <= ST_SUM_FLUSH2;
                end

                ST_SUM_FLUSH2: begin
                    // Last e4_q accumulates into sum_q on this clock edge
                    st_q <= ST_RECIP;
                end

                ST_RECIP: begin
                    reg [4:0] msb_v;
                    reg [7:0] lut_idx;
                    msb_v = find_msb(sum_q);
                    lut_idx = (sum_q >> (msb_v - 5'd8));
                    msb_q <= msb_v;
                    recip_q <= recip_lut(lut_idx);
                    sm_word_q <= '0;
                    sm_sub_q <= 2'd0;
                    st_q <= ST_OUT_RD;
                end

                ST_OUT_RD: begin
                    if (!sm_out_valid || sm_out_ready) begin
                        sm_out_valid <= 1'b0;
                        rd_word_q <= int8_mem[rd_addr];
                        sm_sub_q <= 2'd0;
                        st_q <= ST_OUT_DLY;
                    end
                end

                ST_OUT_DLY: begin
                    rd_word_pipe_q <= rd_word_q;
                    cur_rmax_q     <= row_max_q[rd_bank_q][sm_row_q];
                    st_q <= ST_OUT_EMIT;
                end

                ST_OUT_EMIT: begin
                    if (!sm_out_valid || sm_out_ready) begin
                        sm_out_valid    <= 1'b1;
                        sm_out_row      <= sm_row_q;
                        sm_out_col_tile <= cur_ct;
                        sm_out_group    <= cur_grp;
                        sm_out_sub      <= sm_sub_q;
                        sm_out_int8_vec <= norm_vec;
                        sm_out_mask     <= norm_mask;
                        sm_out_last     <= (sm_row_q == ROW_W'(P - 1)) &&
                                           (sm_word_q == WORDS_PER_ROW - 1) &&
                                           (sm_sub_q == 2'd3);
                        if (sm_sub_q == 2'd3) begin
                            if (sm_word_q == WORDS_PER_ROW - 1) begin
                                if (sm_row_q == ROW_W'(P - 1)) begin
                                    st_q <= ST_OUT_LAST;
                                end else begin
                                    sm_row_q <= sm_row_q + 1'b1;
                                    sm_word_q <= '0;
                                    sum_q <= '0;
                                    st_q <= ST_SUM_RD;
                                end
                            end else begin
                                sm_word_q <= sm_word_q + 4'd1;
                                st_q <= ST_OUT_RD;
                            end
                        end else begin
                            sm_sub_q <= sm_sub_q + 2'd1;
                        end
                    end
                end

                ST_OUT_LAST: begin
                    if (sm_out_ready) begin
                        sm_out_valid <= 1'b0;
                        row_max_init_q[rd_bank_q] <= '0;
                        sm_done <= 1'b1;
                        st_q <= ST_IDLE;
                    end
                end

                default: st_q <= ST_IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
