// Fixed signed-INT4 NPU backend. DSE r2c3 products at E4, ACC32 at E5.
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"
module dsp_mac_array_w4 #(
    // Standalone users can keep the original synchronous clear interface.
    parameter integer GROUP_ACC_CLEAR = 0
) (
    input wire clk, rst, start, mac_enable,
    input wire [`V2_CMD_W-1:0] context_i,
    input wire mac_valid,
    output wire mac_ready,
    input wire [`V2_MAC_BITS(4)-1:0] mac_payload,
    output wire mac_retire_valid,
    output wire [44:0] mac_retire_payload,
    output wire pipe_empty,
    output wire [`V2_P*`V2_C*32-1:0] sum_tile,
    input wire start_next // High on the edge entering START when GROUP_ACC_CLEAR=1.
);
    wire clear = rst || start;
    assign mac_ready = !clear && mac_enable;
    wire fire = mac_valid && mac_ready;
    wire [2:0] plane = mac_payload[34:32];
    wire [4:0] shift = {1'b0, plane, 1'b0};
    reg [3:0] valid_q;
    reg [44:0] tag_q [0:3];
    integer stage;
    always @(posedge clk) begin
        if (clear)
            valid_q <= 4'b0;
        else begin
            valid_q <= {valid_q[2:0], fire};
            if (fire) tag_q[0] <= mac_payload[44:0];
            for (stage=1; stage<4; stage=stage+1)
                if (valid_q[stage-1]) tag_q[stage] <= tag_q[stage-1];
        end
    end
    assign mac_retire_valid = !clear && valid_q[3];
    assign mac_retire_payload = tag_q[3];
    assign pipe_empty = !(|valid_q);

    wire [3*`V2_P-1:0] d;
    wire [`V2_P-1:0] sign_bits;
    wire [4*`V2_C-1:0] weights;
    // Two adjacent r2c3 tiles share one synchronous ACC32 clear driver.
    localparam integer CLEAR_COLUMNS = 6;
    localparam integer CLEAR_GROUPS = (`V2_C + CLEAR_COLUMNS - 1) / CLEAR_COLUMNS;
    genvar r, c, group_no;
    generate
        for (r=0; r<`V2_P; r=r+1) begin : g_input
            wire active = r < context_i[91:88];
            wire [1:0] bg = mac_payload[45+2*r +: 2];
            assign sign_bits[r] = active && mac_payload[45+2*`V2_P+r];
            assign d[3*r +: 3] = active ?
                ({1'b0,bg} + {2'b0,(sign_bits[r] && plane==0)}) : 3'd0;
        end
        for (c=0; c<`V2_C; c=c+1) begin : g_weight
            assign weights[4*c +: 4] = c < context_i[100:92] ?
                mac_payload[45+3*`V2_P+4*c +: 4] : 4'd0;
        end
        for (r=0; r<`V2_P; r=r+2) begin : g_rows
            wire [CLEAR_GROUPS-1:0] acc_clear;
            for (group_no=0; group_no<CLEAR_GROUPS; group_no=group_no+1) begin : g_clear
                if (GROUP_ACC_CLEAR != 0) begin : g_local
                    // Keep equivalent drivers distinct through synthesis/phys_opt.
                    // CHECK pre-arms START. An external reset flushes validity
                    // immediately and reaches the sum registers one edge later.
                    (* DONT_TOUCH = "yes" *) reg acc_clear_q;
                    always @(posedge clk)
                        acc_clear_q <= rst || start_next;
                    assign acc_clear[group_no] = acc_clear_q;
                end else begin : g_direct
                    assign acc_clear[group_no] = clear;
                end
            end
            for (c=0; c<`V2_C; c=c+3) begin : g_columns
                localparam integer NC = (`V2_C-c < 3) ? `V2_C-c : 3;
                wire [2*NC*7-1:0] products;
                wire [2*NC*32-1:0] sums;
                wire product_valid;
                bg_pe_tile #(
                    .WB(4), .R(2), .C(NC), .SOFT(NC==1), .ACT_ON_A(NC!=2),
                    .ACT_OFFSETS(NC==2 ? 64'h0c00 : 64'h1200),
                    .W_OFFSETS(64'h0c0600), .RESET_DATA(0), .SIGN_PIPE_FF(1)
                ) u_tile (
                    .clk(clk), .rst(clear), .ce(1'b1), .in_valid(fire),
                    .d(d[3*r +: 6]), .token_sign(sign_bits[r +: 2]),
                    .w(weights[4*c +: 4*NC]), .w_signed({NC{1'b1}}),
                    .out_valid(product_valid), .products(products)
                );
                bg_pe_accumulate #(
                    .R(2), .C(NC), .USE_DSP_ACC(`V2_W4_DSP_ACC),
                    .RESET_SHIFT(GROUP_ACC_CLEAR == 0)
                ) u_acc (
                    .clk(clk), .rst(acc_clear[c/CLEAR_COLUMNS]), .ce(1'b1),
                    .product_valid(product_valid),
                    .products(products), .act_shift({2{shift}}), .commit_valid(), .sums(sums)
                );
                assign sum_tile[(r*`V2_C+c)*32 +: NC*32] = sums[0 +: NC*32];
                assign sum_tile[((r+1)*`V2_C+c)*32 +: NC*32] = sums[NC*32 +: NC*32];
            end
        end
    endgenerate
endmodule
`default_nettype wire
