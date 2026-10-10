`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/10/31 20:32:08
// Design Name: 
// Module Name: Accelerator_top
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

module Accelerator_top(
    input clk_1G,
    input rst_n_1G,
    input clk_200M,
    input rst_n_200M,
    input ena,
    input config_valid,
    input config_value,
    input sram_input_en,
    input [16-1:0] input_SRAM_init_data,
    input [16-1:0] weight_SRAM_init_data,
    
    output config_ack,
    output quantization_out,
    output [14-1:0] Q_out
    );

wire rst_n_x;
rst_sync rst_sync0 (
    .clk(clk_1G),
    .rst_n(rst_n_1G),
    .rst_n_x(rst_n_x)
    );   

// From DAA, specify the finish of the accumulation
wire ITS_accumulate_finish; 
wire [`EDD_LAYER+1-1:0] EDN0;
wire [`EDD_LAYER+1-1:0] EDN1;
wire poping0;
wire poping1;
wire EDA_FIFO_loading0;
wire EDA_FIFO_loading1;
wire ITSB0_poping_finish;
wire ITSB1_poping_finish;

wire [`EDD_LAYER*`t-1:0] effective_addr;
wire MSD_processing;
wire accumulation_finish;
wire weight_loading_finish;
wire last_digit;
wire compute_en;
//mod by zyzhao{
//wire ITSB0_SRAM_en;
//wire ITSB1_SRAM_en;
wire input_SRAM_en ;
//}
wire [`EDA_SRAM_IO-1:0] EDA0_SRAM_input;
wire [`EDA_SRAM_IO-1:0] EDA1_SRAM_input;
wire ITSB0_load;
wire ITSB1_load;
wire [`INPUT_SRAM_ADDR-1:0] input_token_addr;

wire EDA0_SRAM_wr_en;
wire EDA0_SRAM_rd_en;
wire EDA1_SRAM_wr_en;
wire EDA1_SRAM_rd_en;
wire [`EDA_SRAM_ADDR-1:0] EDA0_rd_addr;
wire [`EDA_SRAM_ADDR-1:0] EDA0_wr_addr;
wire [`EDA_SRAM_ADDR-1:0] EDA1_rd_addr;
wire [`EDA_SRAM_ADDR-1:0] EDA1_wr_addr;

wire processing;
wire weight_load0;
wire weight_load1;
wire second_round_bubble;

wire ITSB0_compute_finish;
wire ITSB1_compute_finish;

wire [3:0] M0_LS1_shift_num;
wire [3:0] M0_LS2_shift_num;
wire [1:0] M0_LS3_shift_num;  

wire input_SRAM_wr_en;
wire input_counter_update;
wire [2:0] init_buffer_counter;
wire [`INPUT_SRAM_ADDR-1:0] input_addr_counter;
wire SRAM_init;
wire Weight_SRAM_init;

wire [9:0] feature_num;
wire sram_init_finish;
wire weight_init_finish;

wire quantizer_hand_shake;
wire quantizer_hand_shake_pulse;

wire [5:0] input_seg;

wire MS_Dw;
wire input_SRAM_init_finish; 
wire Weight_SRAM_rd_en;
wire [`EDD_LAYER+1-1:0] EDN_e;
wire Wait1_Exception;
wire EDN1_Exception;
wire last_seg_freeze;

wire weight_load_st;

Controller Controller0(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .ena(ena),
    
    // ---- chip pin
    .config_valid(config_valid),
    .config_value(config_value),
    // ---- from EDD
    .EDN0(EDN0),
    .EDN1(EDN1),
    .weight_init_finish(weight_init_finish),
        
	// ---- from quantizer 	
	.quantizer_hand_shake(quantizer_hand_shake),	

	// ---- from input_init_buffer
    .input_SRAM_wr_en(input_counter_update),
    // ---- to EDD
    .poping0(poping0),
    .poping1(poping1),
    .EDA_FIFO_loading0(EDA_FIFO_loading0),
    .EDA_FIFO_loading1(EDA_FIFO_loading1),
    .ITSB0_poping_finish(ITSB0_poping_finish),
    .ITSB1_poping_finish(ITSB1_poping_finish),
    .effective_addr(effective_addr),
    .MSD_processing(MSD_processing),
	.ITSB0_compute_finish(ITSB0_compute_finish),
	.ITSB1_compute_finish(ITSB1_compute_finish),
    .last_seg_freeze(last_seg_freeze),
    // ---- to DAA
    .accumulation_finish(accumulation_finish),
	.quantizer_hand_shake_pulse(quantizer_hand_shake_pulse),
    .last_digit(last_digit),
    .compute_en(compute_en),

    .MS_Dw(MS_Dw),
    // to input SRAM
    //mod by zyzhao{
    //.ITSB0_SRAM_en(ITSB0_SRAM_en),   
    .input_SRAM_en(input_SRAM_en),   
    //}
    .ITSB0_load(ITSB0_load),
    //mod by zyzhao{
    //.ITSB1_SRAM_en(ITSB1_SRAM_en),   
    //}
    .ITSB1_load(ITSB1_load),
    .input_token_addr(input_token_addr),
    
    .EDA0_SRAM_wr_en(EDA0_SRAM_wr_en),
    .EDA0_SRAM_rd_en(EDA0_SRAM_rd_en),
    .EDA1_SRAM_wr_en(EDA1_SRAM_wr_en),
    .EDA1_SRAM_rd_en(EDA1_SRAM_rd_en),
    .EDA0_wr_addr(EDA0_wr_addr),
    .EDA0_rd_addr(EDA0_rd_addr),
    .EDA1_wr_addr(EDA1_wr_addr),
    .EDA1_rd_addr(EDA1_rd_addr),
    
    // to Weight SRAM controller
	.input_seg(input_seg),
    .processing(processing),
	.weight_load_st(weight_load_st),
    .weight_load0(weight_load0),
    .weight_load1(weight_load1),
	.weight_loading_finish(weight_loading_finish),
    .Wait1_Exception(Wait1_Exception),
	.EDN1_Exception(EDN1_Exception),
    .EDN_e(EDN_e),
	.second_round_bubble(second_round_bubble),
    
    // to quantizer
    .M0_LS1_shift_num(M0_LS1_shift_num),
    .M0_LS2_shift_num(M0_LS2_shift_num),
    .M0_LS3_shift_num(M0_LS3_shift_num),
    
    // to input_init_buffer
    .input_addr_counter(input_addr_counter),
    .SRAM_init(SRAM_init),
	.Weight_SRAM_init(Weight_SRAM_init),
    .sram_init_finish(sram_init_finish),
    .input_SRAM_init_finish(input_SRAM_init_finish),
    .feature_num(feature_num),

    .config_ack(config_ack)
    );
    
// From controller

// From input SRAM
wire [`p*`d*`t-1:0] ITS_from_SRAM;

wire [`EDA_SRAM_IO-1:0] data_wt_to_EDA0_SRAM;
wire [`EDA_SRAM_IO-1:0] data_wt_to_EDA1_SRAM;
wire [`WEDA-1:0] EDA0;
wire [`WEDA-1:0] EDA1;
// To DAA
wire [`p*`d*16-1:0] p_digits_to_DAA;
wire [`p*16-1:0] p_sign_to_DAA;

Digit_Sparsity_Exploiting_Engine Digit_Sparsity_Exploiting_Engine0(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    
    .poping0(poping0),
    .poping1(poping1),
    .EDA_FIFO_loading0(EDA_FIFO_loading0),
    .EDA_FIFO_loading1(EDA_FIFO_loading1),
    .ITSB0_load(ITSB0_load),
    .ITSB1_load(ITSB1_load), 
    .ITSB0_poping_finish(ITSB0_poping_finish),
    .ITSB1_poping_finish(ITSB1_poping_finish),
	.ITSB0_compute_finish(ITSB0_compute_finish),
	.ITSB1_compute_finish(ITSB1_compute_finish),
    .ITS_load_select(weight_branch_select),
    .ITS_from_SRAM(ITS_from_SRAM),
    .effective_addr(effective_addr),
    .MSD_processing(MSD_processing),
    .Wait1_Exception(Wait1_Exception),
	.EDN1_Exception(EDN1_Exception),
    .last_seg_freeze(last_seg_freeze),
    
    .EDA0_SRAM_input(EDA0_SRAM_input),
    .EDA1_SRAM_input(EDA1_SRAM_input),
    
    // to controller
    .EDN0(EDN0),
    .EDN1(EDN1),
    
    .data_wt_to_EDA0_SRAM(data_wt_to_EDA0_SRAM),
    .data_wt_to_EDA1_SRAM(data_wt_to_EDA1_SRAM),
    .EDA0(EDA0),
    .EDA1(EDA1),
    // to DAA
    .p_digits_to_DAA(p_digits_to_DAA),
    .p_sign_to_DAA(p_sign_to_DAA)
    );
    
    wire [256-1:0] input_SRAM_wr_data;
	wire [256-1:0] input_SRAM_wr_data_sync;
    wire sram_input_valid;
	wire sram_input_ack;

    input_init_buffer input_init_buffer0(
    .clk(clk_200M),
    .rst_n(rst_n_200M),
    .input_SRAM_init_data(input_SRAM_init_data),
    .sram_input_en(sram_input_en),
    .SRAM_init(SRAM_init),
    .sram_init_finish(sram_init_finish),
	.sram_input_valid(sram_input_valid),
    .input_SRAM_wr_data(input_SRAM_wr_data)
    );

	Input_SRAM_wr_controller Input_SRAM_wr_controller0(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .SRAM_init(SRAM_init),
	.input_SRAM_init_finish(input_SRAM_init_finish),
    .sram_input_valid(sram_input_valid),
	.input_SRAM_wr_data(input_SRAM_wr_data),
	
	.input_SRAM_wr_en(input_SRAM_wr_en),
	.input_counter_update(input_counter_update),
    .input_SRAM_wr_data_sync(input_SRAM_wr_data_sync)
    );
    
    sram_combo_512x128 input_SRAM0(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(input_SRAM_wr_en),  
	.wr_addr(input_addr_counter),   
	.wr_data(input_SRAM_wr_data_sync[128*0+:128]),
	.rd_en(input_SRAM_en),
	.rd_addr(input_token_addr),

	.Q(ITS_from_SRAM[128*0+:128])
    );

	sram_combo_512x128 input_SRAM1(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(input_SRAM_wr_en), 
	.wr_addr(input_addr_counter),   
	.wr_data(input_SRAM_wr_data_sync[128*1+:128]),
	.rd_en(input_SRAM_en),
	.rd_addr(input_token_addr),

	.Q(ITS_from_SRAM[128*1+:128])
    );
    
     sram_combo_512x64 EDA_SRAM0(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(EDA0_SRAM_wr_en),
	.wr_addr(EDA0_wr_addr),     
	.wr_data(data_wt_to_EDA0_SRAM),
	.rd_en(EDA0_SRAM_rd_en),
	.rd_addr(EDA0_rd_addr),

	.Q(EDA0_SRAM_input)
    );

	sram_combo_512x64 EDA_SRAM1(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(EDA1_SRAM_wr_en),
	.wr_addr(EDA1_wr_addr),     
	.wr_data(data_wt_to_EDA1_SRAM),
	.rd_en(EDA1_SRAM_rd_en),
	.rd_addr(EDA1_rd_addr),

	.Q(EDA1_SRAM_input)
    );
    
    wire [9:0] Weight_addr;
    wire [9:0] Weight_wr_addr;

    wire [256-1:0] weight_wr_data_from_buffer;
    
    wire weight_bank0_valid;
    wire weight_bank1_valid;
    wire weight_bank2_valid;
    wire weight_bank3_valid;
    wire weight_bank0_write_en;
    wire weight_bank1_write_en;
    wire weight_bank2_write_en;
    wire weight_bank3_write_en;

    wire [256-1:0] weight_SRAM_wr_data;

    Weight_SRAM_controller Weight_SRAM_controller0(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .processing(processing),
    .poping0(poping0),
    .poping1(poping1),
    .weight_loading_finish(weight_loading_finish),
	.weight_load_st(weight_load_st),
    .effective_addr0(EDA0),
    .effective_addr1(EDA1),
    .Wait1_Exception(Wait1_Exception),
	.EDN1_Exception(EDN1_Exception),
    .EDN_e(EDN_e),
	.input_seg(input_seg),
	.second_round_bubble(second_round_bubble),
    .weight_load0(weight_load0),
    .weight_load1(weight_load1),
    
    .feature_num(feature_num),
    .weight_bank0_valid(weight_bank0_valid),
    .weight_bank1_valid(weight_bank1_valid),
    .weight_bank2_valid(weight_bank2_valid),
    .weight_bank3_valid(weight_bank3_valid),

    .weight_SRAM_wr_data(weight_wr_data_from_buffer),

    .weight_branch_select(weight_branch_select),
    .weight_bank0_wr_en(weight_bank0_write_en),
    .weight_bank1_wr_en(weight_bank1_write_en),
    .weight_bank2_wr_en(weight_bank2_write_en),
    .weight_bank3_wr_en(weight_bank3_write_en),

    .weight_SRAM_wr_data_sync(weight_SRAM_wr_data),
    .Weight_wr_addr(Weight_wr_addr),

    .weight_init_finish(weight_init_finish),
    .Weight_SRAM_rd_en(Weight_SRAM_rd_en),
    .Weight_addr(Weight_addr)
    );
    
    weight_init_buffer weight_init_buffer0(
    .clk(clk_200M),
    .rst_n(rst_n_200M),
    .weight_SRAM_init_data(weight_SRAM_init_data),
    .SRAM_init(Weight_SRAM_init),
    .sram_input_en(sram_input_en),
    .sram_init_finish(sram_init_finish),
    .weight_SRAM_wr_data(weight_wr_data_from_buffer),
    .weight_bank0_valid(weight_bank0_valid),
    .weight_bank1_valid(weight_bank1_valid),
    .weight_bank2_valid(weight_bank2_valid),
    .weight_bank3_valid(weight_bank3_valid)
    );
    
    wire [`WEIGHT_D*`b-1:0] weight_row;
    sram_combo_1024x128 Weight_SRAM_model0(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(weight_bank0_write_en),
	.wr_addr(Weight_wr_addr),     
	.wr_data(weight_SRAM_wr_data[128*0+:128]),
	.rd_en(Weight_SRAM_rd_en),
	.rd_addr(Weight_addr),

	.Q(weight_row[0*32*`WEIGHT_D+:32*`WEIGHT_D])           // `b=4 32*4=128
    );
    
    sram_combo_1024x128 Weight_SRAM_model1(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(weight_bank0_write_en),
	.wr_addr(Weight_wr_addr),     
	.wr_data(weight_SRAM_wr_data[128*1+:128]),
	.rd_en(Weight_SRAM_rd_en),
	.rd_addr(Weight_addr),

	.Q(weight_row[1*32*`WEIGHT_D+:32*`WEIGHT_D])           // `b=4 32*4=128
    );
    
    sram_combo_1024x128 Weight_SRAM_model2(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(weight_bank1_write_en),
	.wr_addr(Weight_wr_addr),     
	.wr_data(weight_SRAM_wr_data[128*0+:128]),
	.rd_en(Weight_SRAM_rd_en),
	.rd_addr(Weight_addr),

	.Q(weight_row[2*32*`WEIGHT_D+:32*`WEIGHT_D])           // `b=4 32*4=128
    );
    
    sram_combo_1024x128 Weight_SRAM_model3(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(weight_bank1_write_en),
	.wr_addr(Weight_wr_addr),     
	.wr_data(weight_SRAM_wr_data[128*1+:128]),
	.rd_en(Weight_SRAM_rd_en),
	.rd_addr(Weight_addr),

	.Q(weight_row[3*32*`WEIGHT_D+:32*`WEIGHT_D])           // `b=4 32*4=128
    );

    sram_combo_1024x128 Weight_SRAM_model4(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(weight_bank2_write_en),
	.wr_addr(Weight_wr_addr),     
	.wr_data(weight_SRAM_wr_data[128*0+:128]),
	.rd_en(Weight_SRAM_rd_en),
	.rd_addr(Weight_addr),

	.Q(weight_row[4*32*`WEIGHT_D+:32*`WEIGHT_D])           // `b=4 32*4=128
    );
    
    sram_combo_1024x128 Weight_SRAM_model5(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(weight_bank2_write_en),
	.wr_addr(Weight_wr_addr),     
	.wr_data(weight_SRAM_wr_data[128*1+:128]),
	.rd_en(Weight_SRAM_rd_en),
	.rd_addr(Weight_addr),

	.Q(weight_row[5*32*`WEIGHT_D+:32*`WEIGHT_D])           // `b=4 32*4=128
    );
    
    sram_combo_1024x128 Weight_SRAM_model6(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(weight_bank3_write_en),
	.wr_addr(Weight_wr_addr),     
	.wr_data(weight_SRAM_wr_data[128*0+:128]),
	.rd_en(Weight_SRAM_rd_en),
	.rd_addr(Weight_addr),

	.Q(weight_row[6*32*`WEIGHT_D+:32*`WEIGHT_D])           // `b=4 32*4=128
    );
    
    sram_combo_1024x128 Weight_SRAM_model7(
    .clk(clk_1G),
	.rst_n(rst_n_x),
	.wr_en(weight_bank3_write_en),
	.wr_addr(Weight_wr_addr),     
	.wr_data(weight_SRAM_wr_data[128*1+:128]),
	.rd_en(Weight_SRAM_rd_en),
	.rd_addr(Weight_addr),

	.Q(weight_row[7*32*`WEIGHT_D+:32*`WEIGHT_D])           // `b=4 32*4=128
    );

    wire [`p*14*`b-1:0] output_row;

    DAA DAA0(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[0*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[0*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[0*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[0*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[0*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[0*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[0*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[0*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[0*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[0*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[0*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA1(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[1*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[1*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[1*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[1*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[1*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[1*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[1*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[1*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[1*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[1*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[1*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA2(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[2*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[2*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[2*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[2*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[2*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[2*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[2*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[2*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[2*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[2*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[2*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA3(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[3*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[3*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[3*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[3*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[3*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[3*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[3*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[3*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[3*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[3*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[3*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA4(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[4*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[4*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[4*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[4*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[4*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[4*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[4*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[4*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[4*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[4*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[4*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA5(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[5*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[5*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[5*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[5*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[5*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[5*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[5*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[5*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[5*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[5*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[5*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA6(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[6*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[6*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[6*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[6*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[6*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[6*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[6*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[6*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[6*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[6*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[6*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );

    DAA DAA7(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[7*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[7*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[7*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[7*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[7*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[7*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[7*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[7*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[7*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[7*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[7*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA8(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[8*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[8*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[8*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[8*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[8*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[8*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[8*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[8*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[8*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[8*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[8*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA9(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[9*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[9*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[9*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[9*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[9*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[9*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[9*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[9*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[9*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[9*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[9*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA10(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[10*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[10*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[10*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[10*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[10*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[10*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[10*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[10*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[10*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[10*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[10*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA11(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[11*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[11*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[11*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[11*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[11*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[11*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[11*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[11*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[11*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[11*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[11*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA12(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[12*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[12*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[12*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[12*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[12*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[12*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[12*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[12*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[12*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[12*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[12*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA13(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[13*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[13*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[13*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[13*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[13*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[13*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[13*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[13*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[13*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[13*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[13*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );


    DAA DAA14(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[14*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[14*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[14*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[14*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[14*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[14*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[14*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[14*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[14*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[14*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[14*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );

    DAA DAA15(
    .clk(clk_1G),
    .rst_n(rst_n_x),
    .compute_en(compute_en),

    .signbit(p_sign_to_DAA[15*`p +: `p]),
    .last_digit(last_digit),
    .quantizer_hand_shake(quantizer_hand_shake_pulse),
    .MS_Dw(MS_Dw),
    .input_digit_p0(p_digits_to_DAA[15*`p*`d + 0*`d+:`d]),
    .input_digit_p1(p_digits_to_DAA[15*`p*`d + 1*`d+:`d]),
    .input_digit_p2(p_digits_to_DAA[15*`p*`d + 2*`d+:`d]),
    .input_digit_p3(p_digits_to_DAA[15*`p*`d + 3*`d+:`d]),
    .input_digit_p4(p_digits_to_DAA[15*`p*`d + 4*`d+:`d]),
    .input_digit_p5(p_digits_to_DAA[15*`p*`d + 5*`d+:`d]),
    .input_digit_p6(p_digits_to_DAA[15*`p*`d + 6*`d+:`d]),
    .input_digit_p7(p_digits_to_DAA[15*`p*`d + 7*`d+:`d]),

    .weight_row(weight_row[15*16*`WEIGHT_D+:16*`WEIGHT_D]),
    
    .output_row(output_row[15*`p*`PE_OUT*`PE_BANK+:`p*`PE_OUT*`PE_BANK])
    );

	quantizer quantizer0(
    .clk(clk_200M),
	.rst_n(rst_n_200M),
	.output_from_DAA(output_row),
	.out_valid(accumulation_finish),
	.hand_shake_d1(quantizer_hand_shake),
    .quantization_out(quantization_out),

	.Q_out(Q_out)
    );

endmodule
