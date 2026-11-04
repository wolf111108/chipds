`timescale 1ns/1ps
`default_nettype none

// Shared two-stage multiplier backend. With the enclosing input and output
// registers, all benchmark variants retire after four enabled edges.
module dse_mul25x18 #(
    parameter bit HARD = 0,
    parameter bit ADD_C = 0,
    parameter bit SUB_C = 0
) (
    input wire clk, rst, ce,
    input wire signed [24:0] a,
    input wire signed [17:0] b,
    input wire [47:0] c,
    output wire [47:0] p
);
    if (HARD) begin : g_dsp
        DSP48E1 #(
            .A_INPUT("DIRECT"), .B_INPUT("DIRECT"),
            .AREG(0), .ACASCREG(0), .BREG(0), .BCASCREG(0),
            .MREG(1), .PREG(1), .CREG(ADD_C ? 1 : 0),
            .DREG(0), .ADREG(0), .INMODEREG(0), .OPMODEREG(0),
            .ALUMODEREG(0), .CARRYINREG(0), .CARRYINSELREG(0),
            .USE_DPORT("FALSE"), .USE_MULT("MULTIPLY"), .USE_SIMD("ONE48")
        ) u_dsp (
            .CLK(clk), .A({{5{a[24]}}, a}), .B(b), .C(c), .D(25'd0),
            .ACIN(30'd0), .BCIN(18'd0), .PCIN(48'd0),
            .INMODE(5'd0), .OPMODE(ADD_C ? 7'b0110101 : 7'b0000101),
            .ALUMODE(SUB_C ? 4'b0001 : 4'b0000),
            .CARRYINSEL(3'd0), .CARRYIN(SUB_C),
            .CARRYCASCIN(1'b0), .MULTSIGNIN(1'b0),
            .CEA1(1'b0), .CEA2(1'b0), .CEB1(1'b0), .CEB2(1'b0),
            .CEM(ce), .CEP(ce), .CEC(ce),
            .CEAD(1'b0), .CED(1'b0), .CEINMODE(1'b0), .CECTRL(1'b0),
            .CEALUMODE(1'b0), .CECARRYIN(1'b0),
            .RSTA(1'b0), .RSTB(1'b0), .RSTM(rst), .RSTP(rst), .RSTC(rst),
            .RSTD(1'b0), .RSTINMODE(1'b0), .RSTCTRL(1'b0),
            .RSTALUMODE(1'b0), .RSTALLCARRYIN(1'b0),
            .P(p), .ACOUT(), .BCOUT(), .PCOUT(), .MULTSIGNOUT(),
            .CARRYCASCOUT(), .CARRYOUT(), .PATTERNDETECT(),
            .PATTERNBDETECT(), .OVERFLOW(), .UNDERFLOW()
        );
    end else begin : g_model
        reg signed [42:0] m;
        reg [47:0] c_q, p_q;
        always @(posedge clk) begin
            if (rst) begin
                m <= '0;
                c_q <= '0;
                p_q <= '0;
            end else if (ce) begin
                m <= a * b;
                c_q <= c;
                if (SUB_C)
                    p_q <= {{5{m[42]}}, m} - c_q;
                else
                    p_q <= {{5{m[42]}}, m} + (ADD_C ? c_q : 48'd0);
            end
        end
        assign p = p_q;
    end
endmodule

// d is already the corrected BG magnitude 0..4. Output is before BG shift
// and accumulation, but includes restoration of the original token sign.
module dsp_packing_dse #(
    parameter integer ROWS = 3,
    parameter integer COLS = 2,
    parameter integer MODE = 0, // 0 soft; 1 pack2; 2 hybrid; 3 fabric; 4 add C; 5 subtract C
    parameter integer LAYOUT = 0, // 0: 5/5/5/4 repairs; 1: 6/7/6 repairs
    parameter bit HARD = 0
) (
    input wire clk, rst, ce, in_valid,
    input wire [ROWS*3-1:0] d,
    input wire [COLS*8-1:0] w,
    input wire [ROWS-1:0] token_sign,
    output reg out_valid,
    output reg [ROWS*COLS*11-1:0] products
);
    reg [ROWS*3-1:0] d_q;
    reg [COLS*8-1:0] w_q;
    reg [ROWS-1:0] sign_q, sign_m, sign_p;
    reg [2:0] valid_q;
    wire [ROWS*COLS*11-1:0] unsigned_token_products;

    always @(posedge clk) begin
        if (rst) begin
            d_q <= '0;
            w_q <= '0;
            sign_q <= '0;
            sign_m <= '0;
            sign_p <= '0;
            valid_q <= '0;
            out_valid <= 1'b0;
        end else if (ce) begin
            d_q <= d;
            w_q <= w;
            sign_q <= token_sign;
            sign_m <= sign_q;
            sign_p <= sign_m;
            valid_q <= {valid_q[1:0], in_valid};
            out_valid <= valid_q[2];
        end
    end

    // Legal magnitudes are 0..4, so bit 2 selects 4*w directly.
    function automatic signed [10:0] soft_product(
        input [2:0] magnitude, input signed [7:0] weight
    );
        reg signed [10:0] wide;
        begin
            wide = {{3{weight[7]}}, weight};
            soft_product = magnitude[2] ? (wide <<< 2) :
                ((magnitude[0] ? wide : 11'sd0) +
                 (magnitude[1] ? (wide <<< 1) : 11'sd0));
        end
    endfunction

    // Only the low K product bits are consumed. The input weight is treated
    // as a residue, which works for signed weights as well.
    function automatic [6:0] low_product(
        input [2:0] magnitude, input [6:0] weight
    );
        begin
            low_product = magnitude[2] ? (weight << 2) :
                ((magnitude[0] ? weight : 7'd0) +
                 (magnitude[1] ? (weight << 1) : 7'd0));
        end
    endfunction

    if (MODE == 1 || MODE == 2) begin : g_pack2
        wire [2:0] d0 = d_q[2:0], d1 = d_q[5:3];
        wire [7:0] w0 = w_q[7:0], w1 = w_q[15:8];
        wire [7:0] u0 = {~w0[7], w0[6:0]};
        wire [47:0] p;
        reg [2:0] d0_m, d1_m, d0_p, d1_p;
        dse_mul25x18 #(.HARD(HARD)) u_mul (
            .clk(clk), .rst(rst), .ce(ce),
            .a({2'b00, d1, 17'd0, d0}), .b({w1, 2'b00, u0}),
            .c(48'd0), .p(p)
        );
        always @(posedge clk) begin
            if (rst) begin
                d0_m <= '0;
                d1_m <= '0;
                d0_p <= '0;
                d1_p <= '0;
            end else if (ce) begin
                d0_m <= d0;
                d1_m <= d1;
                d0_p <= d0_m;
                d1_p <= d1_m;
            end
        end
        wire signed [9:0] p01 = p[19:10];
        wire [19:0] upper = p[39:20] + {19'd0, p01[9]};
        assign unsigned_token_products[0  +: 11] = {1'b0, p[9:0]} - {1'b0, d0_p, 7'b0};
        assign unsigned_token_products[11 +: 11] = {p01[9], p01};
        assign unsigned_token_products[22 +: 11] = {1'b0, upper[9:0]} - {1'b0, d1_p, 7'b0};
        assign unsigned_token_products[33 +: 11] = {upper[19], upper[19:10]};
    end

    if (MODE >= 3 && MODE <= 5) begin : g_overpack
        wire [2:0] d0 = d_q[2:0], d1 = d_q[5:3], d2 = d_q[8:6];
        wire [7:0] w0 = w_q[7:0], w1 = w_q[15:8];
        wire [7:0] u0 = {~w0[7], w0[6:0]};
        wire signed [24:0] a;
        wire signed [17:0] b;
        if (LAYOUT == 0) begin : g_rows_a
            assign a = {1'b0, d2, 13'd0, d1, 2'd0, d0};
            assign b = {w1, 2'b00, u0};
        end else begin : g_rows_b
            assign a = {w1, 9'd0, u0};
            assign b = {1'b0, d2, 7'd0, d1, 1'b0, d0};
        end

        // Each lane owns its low residue and sign correction at fixed offsets.
        // Layout 0 residue fields are disjoint. Layout 1 has a triple
        // overlap, so the two nonzero residues at shifts 17 and 21 add.
        wire [47:0] residue_term [0:5];
        wire [47:0] sign_term [0:5];
        wire [47:0] residue_mask = LAYOUT == 0 ?
            (residue_term[1] | residue_term[2] | residue_term[3] | residue_term[4]) :
            ((residue_term[1] + residue_term[3]) | residue_term[2]);
        wire [47:0] sign_mask = sign_term[0] | sign_term[1] | sign_term[2] |
            sign_term[3] | sign_term[4] | sign_term[5];
        wire [47:0] correction = sign_mask - residue_mask;
        wire [47:0] p;
        reg [47:0] correction_m, correction_p;
        if (MODE == 3) begin : g_fabric_c
            always @(posedge clk) begin
                if (rst) begin
                    correction_m <= '0;
                    correction_p <= '0;
                end else if (ce) begin
                    correction_m <= correction;
                    correction_p <= correction_m;
                end
            end
        end
        dse_mul25x18 #(.HARD(HARD), .ADD_C(MODE != 3), .SUB_C(MODE == 5)) u_mul (
            .clk(clk), .rst(rst), .ce(ce), .a(a), .b(b),
            .c(MODE == 5 ? residue_mask : (MODE == 4 ? correction : 48'd0)), .p(p)
        );
        wire [47:0] clean = MODE == 3 ? p + correction_p : p;
        wire borrow_3, borrow_4, borrow_5;
        if (MODE == 5) begin : g_local_borrow
            // Layout 0 only. Once the residue mask is subtracted, the
            // signed lanes can borrow into the next retained field.
            reg [1:0] borrow_m, borrow_p;
            always @(posedge clk) begin
                if (rst) begin
                    borrow_m <= '0;
                    borrow_p <= '0;
                end else if (ce) begin
                    borrow_m <= {w1[7] && (d0 != 0 || d1 != 0), w1[7] && d0 != 0};
                    borrow_p <= borrow_m;
                end
            end
            assign borrow_3 = borrow_p[0];
            assign borrow_4 = borrow_p[1];
            // The unsigned six-bit field underflows only if its
            // correct value was zero and it received a borrow.
            assign borrow_5 = borrow_4 && (&p[30:25]);
        end else begin : g_no_local_borrow
            assign {borrow_3, borrow_4, borrow_5} = 3'b000;
        end

        for (genvar lane = 0; lane < 6; lane = lane + 1) begin : g_lane
            localparam integer ROW = lane / 2;
            localparam integer COL = lane % 2;
            localparam integer ROW_SHIFT = ROW == 0 ? 0 :
                (LAYOUT == 0 ? (ROW == 1 ? 5 : 21) : (ROW == 1 ? 4 : 14));
            localparam integer SHIFT = ROW_SHIFT + COL * (LAYOUT == 0 ? 10 : 17);
            // Row-major layout 0 shifts: 0,10,5,15,21,31.
            // Row-major layout 1 shifts: 0,17,4,21,14,31.
            localparam integer K = LAYOUT == 0 ?
                (lane == 4 ? 4 : (lane >= 1 && lane <= 3 ? 5 : 0)) :
                (lane == 1 ? 7 : ((lane == 2 || lane == 3) ? 6 : 0));
            wire [2:0] di = d_q[ROW*3 +: 3];
            wire [7:0] wi = COL == 0 ? u0 : w1;
            wire [9:0] lane_bits;
            wire borrow = lane == 3 ? borrow_3 :
                          lane == 4 ? borrow_4 : lane == 5 ? borrow_5 : 1'b0;
            wire [9-K:0] high = clean[SHIFT+K +: 10-K] + {{(9-K){1'b0}}, borrow};
            assign sign_term[lane] = (COL == 1 && wi[7] && di != 0) ?
                (48'd1 << (SHIFT + 10)) : 48'd0;
            if (K != 0) begin : g_residue
                wire [6:0] low = low_product(di, wi[6:0]);
                wire [K-1:0] r = low[K-1:0];
                reg [K-1:0] r_m, r_p;
                assign residue_term[lane] = {{(48-K){1'b0}}, r} << SHIFT;
                assign lane_bits = {high, r_p};
                always @(posedge clk) begin
                    if (rst) begin
                        r_m <= '0;
                        r_p <= '0;
                    end else if (ce) begin
                        r_m <= r;
                        r_p <= r_m;
                    end
                end
            end else begin : g_full
                assign residue_term[lane] = 48'd0;
                assign lane_bits = high;
            end

            if (COL == 0) begin : g_unbias
                reg [2:0] d_m, d_p;
                always @(posedge clk) begin
                    if (rst) begin
                        d_m <= '0;
                        d_p <= '0;
                    end else if (ce) begin
                        d_m <= di;
                        d_p <= d_m;
                    end
                end
                assign unsigned_token_products[lane*11 +: 11] =
                    {1'b0, lane_bits} - {1'b0, d_p, 7'b0};
            end else begin : g_sign_extend
                assign unsigned_token_products[lane*11 +: 11] =
                    {lane_bits[9], lane_bits};
            end
        end
    end

    for (genvar lane = 0; lane < ROWS*COLS; lane = lane + 1) begin : g_output
        localparam integer ROW = lane / COLS;
        localparam integer COL = lane % COLS;
        if (MODE == 0 || (MODE == 2 && ROW == 2)) begin : g_soft
            (* use_dsp = "no" *) reg signed [10:0] m, p;
            always @(posedge clk) begin
                if (rst) begin
                    m <= '0;
                    p <= '0;
                end else if (ce) begin
                    m <= soft_product(d_q[ROW*3 +: 3], $signed(w_q[COL*8 +: 8]));
                    p <= m;
                end
            end
            assign unsigned_token_products[lane*11 +: 11] = p;
        end

        wire [10:0] product = unsigned_token_products[lane*11 +: 11];
        always @(posedge clk) begin
            if (rst)
                products[lane*11 +: 11] <= '0;
            else if (ce)
                products[lane*11 +: 11] <= sign_p[ROW] ? -product : product;
        end
    end
endmodule

`default_nettype wire
