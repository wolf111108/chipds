`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/11/10 21:48:28
// Design Name: 
// Module Name: digit_sparsity_detector
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////

module digit_sparsity_detector(
    input clk,
    input rst_n,
    input [`p * `d * `t-1:0] p_ITSs,
    input ITSB0_load,
    input ITSB1_load,
    input [`EDA_SRAM_IO-1:0] EDA0_SRAM_sign,
    input [`EDA_SRAM_IO-1:0] EDA1_SRAM_sign,
    input MSD_processing,
    
    output reg [`EDA_SRAM_IO-1:0] data_wt_to_EDA0_SRAM,
    output reg [`EDA_SRAM_IO-1:0] data_wt_to_EDA1_SRAM,
    output reg [`EDD_LAYER * `ZERO_COUNT_NUM -1 : 0] Zero_counter0,
    output reg [`EDD_LAYER * `ZERO_COUNT_NUM -1 : 0] Zero_counter1,
    output reg D_left_most0,
    output reg D_left_most1,
    output reg [`EDD_LAYER+1-1:0] Digit_sparsity0,
    output reg [`EDD_LAYER+1-1:0] Digit_sparsity1,
    
    output reg [`p*`t-1:0] p_sign
    );

integer i;
integer para;

wire load_sign_from_EDA_SRAM;
assign load_sign_from_EDA_SRAM = ITSB0_load | ITSB1_load;

reg load_sign_from_EDA_SRAM_d1;
always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
		load_sign_from_EDA_SRAM_d1 <= 1'd0;
	end
	else begin
		load_sign_from_EDA_SRAM_d1 <= load_sign_from_EDA_SRAM;
	end
end
wire load_sign_from_EDA_SRAM_ext;
assign load_sign_from_EDA_SRAM_ext = load_sign_from_EDA_SRAM_d1 | load_sign_from_EDA_SRAM;

wire [128-1:0] EDA_SRAM_sign;
assign EDA_SRAM_sign = {EDA1_SRAM_sign, EDA0_SRAM_sign};
always@(*) begin
    if(load_sign_from_EDA_SRAM_ext) begin
        if(MSD_processing) begin
            for(para=0; para<`p; para=para+1) begin
                for(i=0; i<`t; i=i+1) begin
                    p_sign[para*`t + i] = p_ITSs[para*`t*`d + i*`d + 1];
                end
            end
        end
        else begin
            for(para=0; para<`p; para=para+1) begin
                for(i=0; i<`t; i=i+1) begin
                     p_sign[para*`t + i] = EDA_SRAM_sign[para*`t + i];
                end
            end
        end
    end
    else begin
        for(para=0; para<`p; para=para+1) begin
            for(i=0; i<`t; i=i+1) begin
                 p_sign[para*`t + i] = 1'b0;
            end
        end
    end
end

always@(*) begin
    if(MSD_processing) begin
        data_wt_to_EDA0_SRAM = p_sign[`EDA_SRAM_IO*0+:`EDA_SRAM_IO];
        data_wt_to_EDA1_SRAM = p_sign[`EDA_SRAM_IO*1+:`EDA_SRAM_IO];
    end
    else begin
        data_wt_to_EDA0_SRAM = `EDA_SRAM_IO'd0;
        data_wt_to_EDA1_SRAM = `EDA_SRAM_IO'd0;
    end
end

reg [`p*`t-1:0] pos_D;
reg [`p*`t-1:0] neg_D;

always@(*) begin
	if(load_sign_from_EDA_SRAM) begin
		for(para=0; para<`p; para=para+1) begin
		    for(i=0; i<`t; i=i+1) begin
		        pos_D[para*`t+i] = ~|{p_sign[para*`t+i], p_ITSs[para*`t*`d+i*`d+1], p_ITSs[para*`t*`d+i*`d+0]};
		        neg_D[para*`t+i] = &{p_sign[para*`t+i], p_ITSs[para*`t*`d+i*`d+1], p_ITSs[para*`t*`d+i*`d+0]};
		    end
		end
	end
	else begin
		for(para=0; para<`p; para=para+1) begin
		    for(i=0; i<`t; i=i+1) begin
		        pos_D[para*`t+i] = 1'd1;
		        neg_D[para*`t+i] = 1'd0;
		    end
		end
	end
end

reg [`p*`t-1:0] D;
always@(*) begin
    for(i=0; i<`p*`t; i=i+1) begin
        D[i] = |{pos_D[i],neg_D[i]};
    end
end

reg [`t-1:0] D_reg;

always@(*) begin
    for(i=0; i<`t; i=i+1) begin
        D_reg[i] = &{D[0*`t+i], D[1*`t+i], D[2*`t+i], D[3*`t+i], D[4*`t+i], D[5*`t+i], D[6*`t+i], D[7*`t+i]};
    end
end

wire [`EDD_LAYER * `ZERO_COUNT_NUM -1 : 0] Zero_counter_next;
wire [`EDD_LAYER+1-1:0] Digit_sparsity_next;

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Zero_counter0 <= `EDD_LAYER * `ZERO_COUNT_NUM'd0;
        D_left_most0 <= 1'd0;
        Zero_counter1 <= `EDD_LAYER * `ZERO_COUNT_NUM'd0;
        D_left_most1 <= 1'd0;
    end
    else begin
		if(ITSB0_load) begin
	        Zero_counter0 <= Zero_counter_next;
	        D_left_most0 <= D_reg[`t-1];
	        Zero_counter1 <= Zero_counter1;
	        D_left_most1 <= D_left_most1;
		end
        else if(ITSB1_load) begin
            Zero_counter0 <= Zero_counter0;
            D_left_most0 <= D_left_most0;
            Zero_counter1 <= Zero_counter_next;
            D_left_most1 <= D_reg[`t-1];
        end
		else begin
            Zero_counter0 <= Zero_counter0;
            D_left_most0 <= D_left_most0;
            Zero_counter1 <= Zero_counter1;
            D_left_most1 <= D_left_most1;
		end
    end
end

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Digit_sparsity0 <= 5'd16;
        Digit_sparsity1 <= 5'd16;
    end
    else begin
        if(ITSB0_load) begin
            Digit_sparsity0 <= Digit_sparsity_next;
            Digit_sparsity1 <= Digit_sparsity1;
        end
        else if(ITSB1_load) begin
            Digit_sparsity0 <= Digit_sparsity0;
            Digit_sparsity1 <= Digit_sparsity_next;
        end
		else begin
            Digit_sparsity0 <= Digit_sparsity0;
            Digit_sparsity1 <= Digit_sparsity1;
		end
    end
end


assign Zero_counter_next[1*`EDD_LAYER-1:0*`EDD_LAYER] = {1'b0, 1'b0, 1'b0, D_reg[0]};

wire [1:0] D1_adder_o;
assign D1_adder_o = D_reg[1] + D_reg[0];
assign Zero_counter_next[2*`EDD_LAYER-1:1*`EDD_LAYER] = {1'b0, 1'b0, D1_adder_o};

wire [1:0] D2_adder0_o;
wire  D2_adder1_o;
assign D2_adder0_o = D_reg[2] + D1_adder_o[0];
assign D2_adder1_o = D1_adder_o[1] + D2_adder0_o[1];
assign Zero_counter_next[3*`EDD_LAYER-1:2*`EDD_LAYER] = {1'b0, 1'b0, D2_adder1_o, D2_adder0_o[0]};

wire [1:0] D3_adder0_o;
wire [1:0] D3_adder1_o;

assign D3_adder0_o = D_reg[3] + D2_adder0_o[0];
assign D3_adder1_o = D2_adder1_o + D3_adder0_o[1];
assign Zero_counter_next[4*`EDD_LAYER-1:3*`EDD_LAYER] = {1'b0, D3_adder1_o, D3_adder0_o[0]};

wire [1:0] D4_adder0_o;
wire [1:0] D4_adder1_o;
wire D4_adder2_o;

assign D4_adder0_o = D_reg[4] + D3_adder0_o[0];
assign D4_adder1_o = D3_adder1_o[0] + D4_adder0_o[1];
assign D4_adder2_o = D3_adder1_o[1] + D4_adder1_o[1];
assign Zero_counter_next[5*`EDD_LAYER-1:4*`EDD_LAYER] = {1'b0, D4_adder2_o, D4_adder1_o[0], D4_adder0_o[0]};


wire [1:0] D5_adder0_o;
wire [1:0] D5_adder1_o;
wire D5_adder2_o;

assign D5_adder0_o = D_reg[5] + D4_adder0_o[0];
assign D5_adder1_o = D4_adder1_o[0] + D5_adder0_o[1];
assign D5_adder2_o = D4_adder2_o + D5_adder1_o[1];
assign Zero_counter_next[6*`EDD_LAYER-1:5*`EDD_LAYER] = {1'b0, D5_adder2_o, D5_adder1_o[0], D5_adder0_o[0]};


wire [1:0] D6_adder0_o;
wire [1:0] D6_adder1_o;
wire D6_adder2_o;

assign D6_adder0_o = D_reg[6] + D5_adder0_o[0];
assign D6_adder1_o = D5_adder1_o[0] + D6_adder0_o[1];
assign D6_adder2_o = D5_adder2_o + D6_adder1_o[1];
assign Zero_counter_next[7*`EDD_LAYER-1:6*`EDD_LAYER] = {1'b0, D6_adder2_o, D6_adder1_o[0], D6_adder0_o[0]};

wire [1:0] D7_adder0_o;
wire [1:0] D7_adder1_o;
wire [1:0] D7_adder2_o;

assign D7_adder0_o = D_reg[7] + D6_adder0_o[0];
assign D7_adder1_o = D6_adder1_o[0] + D7_adder0_o[1];
assign D7_adder2_o = D6_adder2_o + D7_adder1_o[1];
assign Zero_counter_next[8*`EDD_LAYER-1:7*`EDD_LAYER] = {D7_adder2_o, D7_adder1_o[0], D7_adder0_o[0]};


wire [1:0] D8_adder0_o;
wire [1:0] D8_adder1_o;
wire [1:0] D8_adder2_o;
wire D8_adder3_o;

assign D8_adder0_o = D_reg[8] + D7_adder0_o[0];
assign D8_adder1_o = D7_adder1_o[0] + D8_adder0_o[1];
assign D8_adder2_o = D7_adder2_o[0] + D8_adder1_o[1];
assign D8_adder3_o = D7_adder2_o[1] + D8_adder2_o[1];
assign Zero_counter_next[9*`EDD_LAYER-1:8*`EDD_LAYER] = {D8_adder3_o, D8_adder2_o[0], D8_adder1_o[0], D8_adder0_o[0]};


wire [1:0] D9_adder0_o;
wire [1:0] D9_adder1_o;
wire [1:0] D9_adder2_o;
wire D9_adder3_o;

assign D9_adder0_o = D_reg[9] + D8_adder0_o[0];
assign D9_adder1_o = D8_adder1_o[0] + D9_adder0_o[1];
assign D9_adder2_o = D8_adder2_o[0] + D9_adder1_o[1];
assign D9_adder3_o = D8_adder3_o + D9_adder2_o[1];
assign Zero_counter_next[10*`EDD_LAYER-1:9*`EDD_LAYER] = {D9_adder3_o, D9_adder2_o[0], D9_adder1_o[0], D9_adder0_o[0]};


wire [1:0] D10_adder0_o;
wire [1:0] D10_adder1_o;
wire [1:0] D10_adder2_o;
wire D10_adder3_o;

assign D10_adder0_o = D_reg[10] + D9_adder0_o[0];
assign D10_adder1_o = D9_adder1_o[0] + D10_adder0_o[1];
assign D10_adder2_o = D9_adder2_o[0] + D10_adder1_o[1];
assign D10_adder3_o = D9_adder3_o + D10_adder2_o[1];
assign Zero_counter_next[11*`EDD_LAYER-1:10*`EDD_LAYER] = {D10_adder3_o, D10_adder2_o[0], D10_adder1_o[0], D10_adder0_o[0]};


wire [1:0] D11_adder0_o;
wire [1:0] D11_adder1_o;
wire [1:0] D11_adder2_o;
wire D11_adder3_o;

assign D11_adder0_o = D_reg[11] + D10_adder0_o[0];
assign D11_adder1_o = D10_adder1_o[0] + D11_adder0_o[1];
assign D11_adder2_o = D10_adder2_o[0] + D11_adder1_o[1];
assign D11_adder3_o = D10_adder3_o + D11_adder2_o[1];
assign Zero_counter_next[12*`EDD_LAYER-1:11*`EDD_LAYER] = {D11_adder3_o, D11_adder2_o[0], D11_adder1_o[0], D11_adder0_o[0]};


wire [1:0] D12_adder0_o;
wire [1:0] D12_adder1_o;
wire [1:0] D12_adder2_o;
wire D12_adder3_o;

assign D12_adder0_o = D_reg[12] + D11_adder0_o[0];
assign D12_adder1_o = D11_adder1_o[0] + D12_adder0_o[1];
assign D12_adder2_o = D11_adder2_o[0] + D12_adder1_o[1];
assign D12_adder3_o = D11_adder3_o + D12_adder2_o[1];
assign Zero_counter_next[13*`EDD_LAYER-1:12*`EDD_LAYER] = {D12_adder3_o, D12_adder2_o[0], D12_adder1_o[0], D12_adder0_o[0]};


wire [1:0] D13_adder0_o;
wire [1:0] D13_adder1_o;
wire [1:0] D13_adder2_o;
wire D13_adder3_o;

assign D13_adder0_o = D_reg[13] + D12_adder0_o[0];
assign D13_adder1_o = D12_adder1_o[0] + D13_adder0_o[1];
assign D13_adder2_o = D12_adder2_o[0] + D13_adder1_o[1];
assign D13_adder3_o = D12_adder3_o + D13_adder2_o[1];
assign Zero_counter_next[14*`EDD_LAYER-1:13*`EDD_LAYER] = {D13_adder3_o, D13_adder2_o[0], D13_adder1_o[0], D13_adder0_o[0]};


wire [1:0] D14_adder0_o;
wire [1:0] D14_adder1_o;
wire [1:0] D14_adder2_o;
wire D14_adder3_o;

assign D14_adder0_o = D_reg[14] + D13_adder0_o[0];
assign D14_adder1_o = D13_adder1_o[0] + D14_adder0_o[1];
assign D14_adder2_o = D13_adder2_o[0] + D14_adder1_o[1];
assign D14_adder3_o = D13_adder3_o + D14_adder2_o[1];
assign Zero_counter_next[15*`EDD_LAYER-1:14*`EDD_LAYER] = {D14_adder3_o, D14_adder2_o[0], D14_adder1_o[0], D14_adder0_o[0]};


wire [1:0] D15_adder0_o;
wire [1:0] D15_adder1_o;
wire [1:0] D15_adder2_o;
wire [1:0] D15_adder3_o;

assign D15_adder0_o = D_reg[15] + D14_adder0_o[0];
assign D15_adder1_o = D14_adder1_o[0] + D15_adder0_o[1];
assign D15_adder2_o = D14_adder2_o[0] + D15_adder1_o[1];
assign D15_adder3_o = D14_adder3_o + D15_adder2_o[1];
assign Digit_sparsity_next = {D15_adder3_o, D15_adder2_o[0], D15_adder1_o[0], D15_adder0_o[0]};

endmodule
