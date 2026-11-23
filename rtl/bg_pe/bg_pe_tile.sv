// =====================================================================
// File: bg_pe_tile.sv
// Author: Codex; contact: github.com/wolf111108/chipds/issues
// Date: 2026-11-12; Revision: see git history.
// Exact outer-product tile. See docs/experiments/BG_PE_DSE.md.
// Parameters: WB=2/4, R/C=positive dimensions, SOFT=0/1,
// ACT_ON_A=0/1; packed 8-bit constant offsets, GATE_ZERO=0/1.
// E1 input/normalization, E2 multiply/correction, E3 DSP ALU,
// E4 signed products. Synchronous rst overrides global ce.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
module bg_pe_tile #(
    parameter integer WB = 4,
    parameter integer R = 2,
    parameter integer C = 2,
    parameter integer SOFT = 0,
    parameter integer ACT_ON_A = 1,
    parameter [63:0] ACT_OFFSETS = 64'h0c00,
    parameter [63:0] W_OFFSETS = 64'h0600,
    parameter integer GATE_ZERO = 0,
    parameter integer RESET_DATA = 1,
    parameter integer SIGN_PIPE_FF = 0
) (
    input wire clk, // Rising-edge core clock.
    input wire rst, // Synchronous active-high; aborts pipeline even ce=0.
    input wire ce, // Holds data and valid when low.
    input wire in_valid, // One vector per enabled edge; low inserts bubble.
    input wire [3*R-1:0] d, // LSB-first compensated activation magnitudes 0..4.
    input wire [R-1:0] token_sign, // Negate corresponding activation row.
    input wire [WB*C-1:0] w, // Raw weight BG, column 0 in least significant bits.
    input wire [C-1:0] w_signed, // 1: signed top BG; 0: unsigned lower BG.
    output reg out_valid, // Holds with products under ce=0.
    output reg [R*C*(WB+3)-1:0] products // Signed row-major WB+3-bit results.
);
    localparam integer SLOT = WB + 2;
    localparam integer PW = WB + 3;
    reg [3*R-1:0] d_q;
    reg [WB*C-1:0] mag_q;
    wire [R-1:0] sign_p;
    wire [C-1:0] neg_p;
    // W4 consumes products only under out_valid. Standalone tiles retain
    // the default zero payload on reset for existing callers.
    wire data_rst = (RESET_DATA != 0) && rst;
    reg [2:0] valid_q;
    reg active_m, active_p;
    wire [WB*C-1:0] mag_in;
    wire [C-1:0] neg_in;
    wire [R+C-1:0] input_signs = {token_sign, neg_in};
    wire active_q = (|d_q) && (|mag_q);
    genvar col;
    generate
        // Delay the row and column signs to match the E3 magnitude. Only
        // the W4 NPU requests FFs; other tiles retain automatic SRL inference.
        if (SIGN_PIPE_FF != 0) begin : g_ff_signs
            (* shreg_extract = "no" *) reg [R+C-1:0] e1, e2, e3;
            always @(posedge clk) begin
                if (data_rst) {e3, e2, e1} <= '0;
                else if (ce)  {e3, e2, e1} <= {e2, e1, input_signs};
            end
            assign {sign_p, neg_p} = e3;
        end else begin : g_auto_signs
            reg [R+C-1:0] e1, e2, e3;
            always @(posedge clk) begin
                if (data_rst) {e3, e2, e1} <= '0;
                else if (ce)  {e3, e2, e1} <= {e2, e1, input_signs};
            end
            assign {sign_p, neg_p} = e3;
        end
        for (col = 0; col < C; col = col + 1) begin : g_normalize
            wire [WB-1:0] raw = w[col*WB +: WB];
            assign neg_in[col] = w_signed[col] && raw[WB-1];
            assign mag_in[col*WB +: WB] = neg_in[col] ? -raw : raw;
        end
    endgenerate
    always @(posedge clk) begin
        if (rst) begin
            valid_q <= '0;
            out_valid <= 1'b0;
        end else if (ce) begin
            valid_q <= {valid_q[1:0], in_valid};
            out_valid <= valid_q[2];
        end
    end
    always @(posedge clk) begin
        if (data_rst) begin
            d_q <= '0;
            mag_q <= '0;
            active_m <= 1'b0;
            active_p <= 1'b0;
        end else if (ce) begin
            d_q <= d;
            mag_q <= mag_in;
            active_m <= active_q;
            active_p <= active_m;
        end
    end

    // Return one input's fixed starting bit from the generator's manifest.
    function automatic integer apos(input integer row);
        apos = {24'd0, ACT_OFFSETS[8*row +: 8]};
    endfunction
    function automatic integer wpos(input integer column);
        wpos = {24'd0, W_OFFSETS[8*column +: 8]};
    endfunction
    // Remove the low bits overlapping the preceding product's full slot.
    function automatic integer residual_bits(input integer row, column);
        integer rr, cc, here, other, previous;
        begin
            here = apos(row) + wpos(column);
            previous = -SLOT;
            for (rr = 0; rr < R; rr = rr + 1) begin
                for (cc = 0; cc < C; cc = cc + 1) begin
                    other = apos(rr) + wpos(cc);
                    if ((other < here) && (other > previous)) begin
                        previous = other;
                    end
                end
            end
            residual_bits = (here-previous < SLOT) ? SLOT-(here-previous) : 0;
        end
    endfunction
    // Selection/constant shifts only; fabric multiplier cannot infer a DSP.
    function automatic [SLOT-1:0] soft_mul(
        input [2:0] magnitude,
        input [WB-1:0] weight_mag
    );
        reg [SLOT-1:0] extended;
        begin
            extended = {{2{1'b0}}, weight_mag};
            if (magnitude[2]) begin
                soft_mul = extended << 2;
            end else begin
                soft_mul = (magnitude[0] ? extended : {SLOT{1'b0}}) +
                           (magnitude[1] ? (extended << 1) : {SLOT{1'b0}});
            end
        end
    endfunction

    wire [R*C*SLOT-1:0] magnitudes_p;
    wire [R*C-1:0] result_active_p;
    generate
        if (SOFT != 0) begin : g_soft
            // Packed banks avoid thousands of resolved bus drivers in the
            // simulator. Each lane remains an independent fabric multiply.
            (* use_dsp = "no" *) reg [R*C*SLOT-1:0] soft_m;
            reg [R*C*SLOT-1:0] soft_p;
            reg [R*C-1:0] lane_active_m, lane_active_p;
            integer sr, sc;
            always @(posedge clk) begin
                if (data_rst) begin
                    soft_m <= '0;
                    soft_p <= '0;
                    lane_active_m <= '0;
                    lane_active_p <= '0;
                end else if (ce) begin
                    lane_active_p <= lane_active_m;
                    for (sr=0; sr<R; sr=sr+1) begin
                        for (sc=0; sc<C; sc=sc+1) begin
                            lane_active_m[sr*C+sc] <=
                                (|d_q[3*sr +: 3]) && (|mag_q[WB*sc +: WB]);
                            // A strong soft baseline gates each scalar lane;
                            // DSP candidates can gate only their entire tile.
                            if ((GATE_ZERO == 0) ||
                                ((|d_q[3*sr +: 3]) && (|mag_q[WB*sc +: WB]))) begin
                                soft_m[(sr*C+sc)*SLOT +: SLOT] <=
                                    soft_mul(d_q[3*sr +: 3], mag_q[WB*sc +: WB]);
                            end
                            if ((GATE_ZERO == 0) || lane_active_m[sr*C+sc]) begin
                                soft_p[(sr*C+sc)*SLOT +: SLOT] <= soft_m[(sr*C+sc)*SLOT +: SLOT];
                            end
                        end
                    end
                end
            end
            assign magnitudes_p = soft_p;
            assign result_active_p = lane_active_p;
        end else begin : g_packed
            assign result_active_p = {R*C{active_p}};
            reg [24:0] packed_a;
            reg [17:0] packed_b;
            reg [47:0] residual_sum;
            integer rr, cc;
            wire [47:0] residues [0:R*C-1];
            wire [47:0] packed_p;
            // A is positive (bit24=0); B may use its unsigned bit17.
            // signed(A)*signed(B) + bit17(B)*(A<<18) equals unsigned A*B.
            wire [47:0] unsigned_fix = packed_b[17] ?
                ({23'd0, packed_a} << 18) : 48'd0;
            wire [47:0] correction = unsigned_fix - residual_sum;
            always @(*) begin
                packed_a = 25'd0;
                packed_b = 18'd0;
                for (rr = 0; rr < R; rr = rr + 1) begin
                    if (ACT_ON_A != 0) begin
                        packed_a = packed_a | ({22'd0, d_q[3*rr +: 3]} << apos(rr));
                    end else begin
                        packed_b = packed_b | ({15'd0, d_q[3*rr +: 3]} << apos(rr));
                    end
                end
                for (cc = 0; cc < C; cc = cc + 1) begin
                    if (ACT_ON_A != 0) begin
                        packed_b = packed_b | ({{(18-WB){1'b0}}, mag_q[WB*cc +: WB]} << wpos(cc));
                    end else begin
                        packed_a = packed_a | ({{(25-WB){1'b0}}, mag_q[WB*cc +: WB]} << wpos(cc));
                    end
                end
                residual_sum = 48'd0;
                for (rr = 0; rr < R*C; rr = rr + 1) begin
                    residual_sum = residual_sum + residues[rr];
                end
            end
            bg_pe_dsp u_bg_pe_dsp (
                .clk(clk), .rst(data_rst),
                .ce_m(ce && ((GATE_ZERO == 0) || active_q)),
                .ce_p(ce && ((GATE_ZERO == 0) || active_m)),
                .a(packed_a), .b(packed_b), .c(correction), .p(packed_p)
            );
            genvar row, column;
            for (row = 0; row < R; row = row + 1) begin : g_row
                for (column = 0; column < C; column = column + 1) begin : g_col
                    localparam integer BASE = apos(row) + wpos(column);
                    localparam integer K = residual_bits(row, column);
                    localparam integer INDEX = row*C+column;
                    if (K > 0) begin : g_overlap
                        // Only the K least significant bits survive synthesis.
                        wire [SLOT-1:0] full_residue = soft_mul(
                            d_q[3*row +: 3], mag_q[WB*column +: WB]);
                        wire [K-1:0] low = full_residue[K-1:0];
                        reg [K-1:0] low_m, low_p;
                        assign residues[INDEX] = {{(48-K){1'b0}}, low} << BASE;
                        always @(posedge clk) begin
                            if (data_rst) begin
                                low_m <= '0;
                                low_p <= '0;
                            end else if (ce) begin
                                low_m <= low;
                                low_p <= low_m;
                            end
                        end
                        assign magnitudes_p[INDEX*SLOT +: SLOT] =
                            {packed_p[BASE+K +: SLOT-K], low_p};
                    end else begin : g_nonoverlap
                        assign residues[INDEX] = 48'd0;
                        assign magnitudes_p[INDEX*SLOT +: SLOT] = packed_p[BASE +: SLOT];
                    end
                end
            end
        end
    endgenerate
    genvar row_out, col_out;
    generate
        for (row_out = 0; row_out < R; row_out = row_out + 1) begin : g_output_row
            for (col_out = 0; col_out < C; col_out = col_out + 1) begin : g_output_col
                localparam integer INDEX = row_out*C+col_out;
                wire signed [PW-1:0] positive =
                    $signed({1'b0, magnitudes_p[INDEX*SLOT +: SLOT]});
                always @(posedge clk) begin
                    if (data_rst) begin
                        products[INDEX*PW +: PW] <= '0;
                    end else if (ce) begin
                        if ((GATE_ZERO != 0) && !result_active_p[INDEX]) begin
                            products[INDEX*PW +: PW] <= '0;
                        end else begin
                            products[INDEX*PW +: PW] <=
                                (sign_p[row_out] ^ neg_p[col_out]) ? -positive : positive;
                        end
                    end
                end
            end
        end
    endgenerate
`ifndef SYNTHESIS
    integer check_r, check_c, check_r2, check_c2;
    initial begin
        if ((WB != 2 && WB != 4) || R < 1 || C < 1) begin
            $fatal(1, "bg_pe_tile: invalid dimensions/precision");
        end
        if (SOFT == 0) begin
            if (R > 8 || C > 8) begin
                $fatal(1, "bg_pe_tile: packed offsets support at most 8 fields");
            end
            for (check_r = 0; check_r < R; check_r = check_r + 1) begin
                if (apos(check_r)+3 > ((ACT_ON_A != 0) ? 24 : 18)) begin
                    $fatal(1, "bg_pe_tile: activation input exceeds DSP payload");
                end
                for (check_c = 0; check_c < C; check_c = check_c + 1) begin
                    if (wpos(check_c)+WB > ((ACT_ON_A != 0) ? 18 : 24)) begin
                        $fatal(1, "bg_pe_tile: weight input exceeds DSP payload");
                    end
                    for (check_r2 = 0; check_r2 < R; check_r2 = check_r2 + 1) begin
                        for (check_c2 = 0; check_c2 < C; check_c2 = check_c2 + 1) begin
                            if ((check_r*C+check_c != check_r2*C+check_c2) &&
                                (apos(check_r)+wpos(check_c) == apos(check_r2)+wpos(check_c2))) begin
                                $fatal(1, "bg_pe_tile: colliding product starts");
                            end
                        end
                    end
                end
            end
        end
    end
    always @(posedge clk) begin
        if (!rst && ce && in_valid) begin
            for (check_r = 0; check_r < R; check_r = check_r + 1) begin
                if (d[3*check_r +: 3] > 3'd4) begin
                    $fatal(1, "bg_pe_tile: d outside compensated 0..4 domain");
                end
            end
        end
    end
`endif
endmodule
`default_nettype wire
