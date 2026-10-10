`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/10/31 11:32:54
// Design Name: 
// Module Name: Controller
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

module Controller(
    input clk,
    input rst_n,
    input ena,
    
    // ---- chip pin
    input config_valid,
    input config_value,
    // ---- from EDD
    input [`EDD_LAYER+1-1:0] EDN0,
    input [`EDD_LAYER+1-1:0] EDN1, 
    input weight_init_finish,

	// ---- from quantizer 	
	input quantizer_hand_shake,	

	// ---- from input_init_buffer
	input input_SRAM_wr_en,
	
    // ---- to EDD
    output poping0,
    output poping1,
    output EDA_FIFO_loading0,
    output EDA_FIFO_loading1,
    output ITSB0_poping_finish,
    output ITSB1_poping_finish,
    output [`EDD_LAYER*`t-1:0] effective_addr,
    output MSD_processing,
	output reg ITSB0_compute_finish,
	output reg ITSB1_compute_finish,
    output last_seg_freeze,
    
    // ---- to DAA
    output reg accumulation_finish,
	output quantizer_hand_shake_pulse,
    output last_digit,
    output compute_en,
    output MS_Dw,
   
    // to input SRAM
    output input_SRAM_en,   
    output reg ITSB0_load,
    
    output reg ITSB1_load,
    output reg [`INPUT_SRAM_ADDR-1:0] input_token_addr,
    
    // to EDA SRAM
    output reg EDA0_SRAM_wr_en,
    output reg EDA0_SRAM_rd_en,
    output reg EDA1_SRAM_wr_en,
    output reg EDA1_SRAM_rd_en,
    output reg [`EDA_SRAM_ADDR-1:0] EDA0_wr_addr,
    output reg [`EDA_SRAM_ADDR-1:0] EDA0_rd_addr,
    output reg [`EDA_SRAM_ADDR-1:0] EDA1_wr_addr,
    output reg [`EDA_SRAM_ADDR-1:0] EDA1_rd_addr,
    
    // to Weight SRAM controller
	output [5:0] input_seg,
    output processing,
	output weight_load_st,
    output reg weight_load0,
    output reg weight_load1,
    output Wait1_Exception,
	output EDN1_Exception,
	output weight_loading_finish,
    output reg [`EDD_LAYER+1-1:0] EDN_e,
	output reg second_round_bubble,
    
    // to quantizer
    output [3:0] M0_LS1_shift_num,
    output [3:0] M0_LS2_shift_num,
    output [1:0] M0_LS3_shift_num,

    // to input_init_buffer
    output [`INPUT_SRAM_ADDR-1:0] input_addr_counter,
    output SRAM_init,
	output Weight_SRAM_init,
    output reg input_SRAM_init_finish,
    output reg sram_init_finish,
    output [9:0] feature_num,

    output config_ack
    );
    

localparam IDLE        = 4'd0;
localparam CONFIG      = 4'd1;
localparam WEIGHT_SRAM_INITIAL   = 4'd2;
localparam SRAM_INITIAL = 4'd3;
localparam SC  = 4'd4;
localparam WC  = 4'd5;
localparam CS  = 4'd6;
localparam CW  = 4'd7;
localparam SS = 4'd8;


                        /** User Config Register Declaration **/
//--  General Config register  --//
//--  coding scheme:
//--  [2:0] significance [4:3] weight_significance [12:5] ntokens  [18:13] input_seg  [22:19]: output_seg  [26:23] M0_LS1_shift_num   [30:27] M0_LS2_shift_num   [34:31] M0_LS2_shift_num   [35] first_weight_column_produce
    reg [`CONFIG_BIT-1:0] General_config;
    
    wire [2:0] significance;
    wire [1:0] weight_significance;
    assign significance = General_config[2:0];
    assign weight_significance = General_config[4:3];  
    
    assign MS_Dw = (weight_significance == 2'd0);

    wire [7:0] ntokens;
    assign ntokens = General_config[12:5];

    
    assign input_seg = General_config[18:13];
    assign feature_num = input_seg<<4;
    
    wire [3:0] output_seg;
    assign output_seg = General_config[22:19];
 
    assign M0_LS1_shift_num = General_config[26:23];
    assign M0_LS2_shift_num = General_config[30:27];
    assign M0_LS3_shift_num = General_config[32:31];
    
	wire [1:0] mode;
	assign mode = General_config[34:33];
    wire first_weight_column_produce;
    assign first_weight_column_produce = General_config[35];
    
/// config value sync
    reg [2:0] config_valid_sync;
    always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
		config_valid_sync <= 3'd0;
	end
	else begin
		config_valid_sync <= {config_valid_sync[1:0], config_valid};
	end
    end

    wire config_valid_shake_pulse;
    assign config_valid_shake_pulse = config_valid_sync[1] & (~config_valid_sync[2]);
    assign config_ack = config_valid_sync[1];

/////////////////------------------------------------------------/////////////////////
/////////////////////////////  [1]. User Defined Register ////////////////////////////
/////////////////------------------------------------------------////////////////////
reg processing_finish;
reg ITSB0_squeeze_finish;
reg ITSB1_squeeze_finish;


// FSM registers
reg [3:0] accelerator_st;
reg [3:0] accelerator_next_st;

reg [5:0] Config_counter;
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Config_counter  <= 6'd0;
    end
	else if(accelerator_st == CONFIG) begin
		if(config_valid_shake_pulse) begin
		    Config_counter <= Config_counter + 1'd1;
		end 
		else begin
		    Config_counter <= Config_counter;
		end
	end
	else begin
		Config_counter <= 6'd0;
	end
end

integer i;
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        General_config    <= `CONFIG_BIT'd0;
    end
    else if(config_valid_shake_pulse) begin
        General_config[0] <= config_value;
        for(i=0; i<`CONFIG_BIT-1 ;i=i+1) begin
            General_config[i+1] <= General_config[i];
        end
    end 
    else begin
        General_config <= General_config;
    end
end

reg ITSB0_SRAM_en;   
reg ITSB1_SRAM_en;


////////////////////////////////  ena signal  //////////////////////////////////////

reg [1:0] ena_sync;
always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
		ena_sync <= 2'd0;
	end
	else begin
		ena_sync <= {ena_sync[0], ena};
	end
end

/////////////////------------------------------------------------/////////////////////
////////////////////               [2]. FSM                   ////////////////////////
/////////////////------------------------------------------------////////////////////

always @(posedge clk or negedge rst_n)
begin
    if (!rst_n)
    begin
        accelerator_st <= IDLE; 
    end 
    else if (ena_sync[1])
    begin 
        accelerator_st <= accelerator_next_st;
    end 
    else 
    begin
        accelerator_st <= IDLE; 
    end  
end
    
always @(*)
    begin
    case (accelerator_st)
        IDLE:
        begin 
            if (config_valid_shake_pulse) accelerator_next_st = CONFIG;
            else accelerator_next_st = IDLE;
        end 
        
        CONFIG:
        begin
            if (Config_counter == 6'd35 && mode == 2'd1)
            begin
                accelerator_next_st = SRAM_INITIAL;
            end 
			else if (Config_counter == 6'd35  )         // Config_Bits -2
            begin 
                accelerator_next_st = WEIGHT_SRAM_INITIAL;
            end 
            else 
            begin
                accelerator_next_st = CONFIG;
            end 
        end 
		WEIGHT_SRAM_INITIAL:
        begin
            if (weight_init_finish)         // Config_Bits -2
            begin 
                accelerator_next_st = SRAM_INITIAL;
            end 
            else 
            begin
                accelerator_next_st = WEIGHT_SRAM_INITIAL;
            end 
        end 
        SRAM_INITIAL: 
        begin
            if (sram_init_finish)
            begin 
                accelerator_next_st = SC;
            end 
            else 
            begin
                accelerator_next_st = SRAM_INITIAL;
            end 
        end
        SC:
        begin
            if (processing_finish)
            begin 
                accelerator_next_st = IDLE;
            end 
            else if(ITSB0_squeeze_finish && ~ITSB1_compute_finish) begin
                accelerator_next_st = WC;
            end
            else if(ITSB0_squeeze_finish && ITSB1_compute_finish) begin
                accelerator_next_st = CS;
            end
            else if(ITSB1_compute_finish) begin
                accelerator_next_st = SS;
            end
            else begin
                accelerator_next_st = SC;
            end 
        end 
        WC:
        begin
            if (processing_finish)
            begin 
                accelerator_next_st = IDLE;
            end 
            else if(ITSB0_squeeze_finish && ITSB1_compute_finish) begin
                accelerator_next_st = CS;
            end
            else begin
                accelerator_next_st = WC;
            end 
        end 
        CS:
        begin
            if (processing_finish)
            begin 
                accelerator_next_st = IDLE;
            end 
            else if(ITSB1_squeeze_finish && ~ITSB0_compute_finish) begin
                accelerator_next_st = CW;
            end
            else if(ITSB1_squeeze_finish && ITSB0_compute_finish) begin
                accelerator_next_st = SC;
            end
            else if(ITSB0_compute_finish) begin
                accelerator_next_st = SS;
            end
            else begin
                accelerator_next_st = CS;
            end 
        end 
        CW:
        begin
            if (processing_finish)
            begin 
                accelerator_next_st = IDLE;
            end 
            else if(ITSB1_squeeze_finish && ITSB0_compute_finish) begin
                accelerator_next_st = SC;
            end
            else begin
                accelerator_next_st = CW;
            end 
        end 
        SS:
        begin
            if (processing_finish)
            begin 
                accelerator_next_st = IDLE;
            end 
			else if( ITSB1_squeeze_finish && ITSB0_squeeze_finish) begin
				accelerator_next_st = WC;
			end
            else if( ITSB1_squeeze_finish ) begin
                accelerator_next_st = SC;
            end
            else if( ITSB0_squeeze_finish ) begin
                accelerator_next_st = CS;
            end
            else begin
                accelerator_next_st = SS;
            end 
        end
        default: accelerator_next_st = IDLE;
	endcase
end

/////////////////------------------------------------------------/////////////////////
/////////////////////////////  [3]. Counters ////////////////////////////
/////////////////------------------------------------------------////////////////////

wire ITSB0_compute;
wire ITSB0_squeeze;
wire ITSB0_wait;
wire ITSB1_compute;
wire ITSB1_squeeze;
wire ITSB1_wait;
assign processing = (accelerator_st == SC) | (accelerator_st == WC) | (accelerator_st == CS) | (accelerator_st == CW)| (accelerator_st == SS);

reg [5:0] Input_seg_counter;
reg [2:0] Significance_counter;
reg [7:0] N_round;
reg [`EDD_LAYER-1:0] ITSB0_Phase_counter;
reg [`EDD_LAYER-1:0] ITSB1_Phase_counter;

reg [`EDD_LAYER-1:0] Poping0_Counter;
reg [`EDD_LAYER-1:0] Poping1_Counter;

wire ITS_accumulate_finish;
assign ITS_accumulate_finish = ITSB0_compute_finish | ITSB1_compute_finish;
assign SRAM_init = (accelerator_st == SRAM_INITIAL);
assign Weight_SRAM_init = (accelerator_st == WEIGHT_SRAM_INITIAL);
//-- 1. Input_seg_counter  --//
// Specify the Input Token Segment (ITS) index
wire significance_finish;
assign significance_finish = (Input_seg_counter == input_seg-1'b1) && ITS_accumulate_finish;
reg significance_finish_delay_1clk;
wire significance_finish_ext;
assign significance_finish_ext =  significance_finish_delay_1clk | accumulation_finish;

assign weight_loading_finish = significance_finish_ext | significance_finish;

assign weight_load_st = (accelerator_st == WEIGHT_SRAM_INITIAL) || (accelerator_st == SRAM_INITIAL);

// The ITS is not loaded when the ITSB first enter into the compute state
// first two round of ITS loop should be skipped 
reg first_round_bubble;


always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
        first_round_bubble <= 1'b0;
    end
	else begin
		if(processing && ITS_accumulate_finish)
			first_round_bubble <= 1'b1;
		else if(processing_finish)
			first_round_bubble <= 1'b0;
		else 
			first_round_bubble <= first_round_bubble;
	end
end

always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
        second_round_bubble <= 1'b0;
    end
	else begin
		if(first_round_bubble && ITS_accumulate_finish)
			second_round_bubble <= 1'b1;
		else if(processing_finish)
			second_round_bubble <= 1'b0;
		else 
			second_round_bubble <= second_round_bubble;
	end
end

always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Input_seg_counter <= 6'd0;
    end
    else if(SRAM_init) begin
        if((Input_seg_counter == input_seg-1'b1) && input_SRAM_wr_en) begin
            Input_seg_counter <= 6'd0;
        end
        else if(input_SRAM_wr_en) begin
            Input_seg_counter <= Input_seg_counter + 1'b1;
        end
        else begin
            Input_seg_counter <= Input_seg_counter;
        end
    end
    else if(processing)
	if (significance_finish_ext) begin
		Input_seg_counter <= Input_seg_counter;
	end
        else if (significance_finish)
            Input_seg_counter <= 0;
        else if(ITS_accumulate_finish && second_round_bubble)
            Input_seg_counter <= Input_seg_counter + 1'b1;
        else begin
            Input_seg_counter <= Input_seg_counter;
        end 
    else begin
        Input_seg_counter <= 6'd0;
    end
end

assign last_seg_freeze = (Input_seg_counter == input_seg-1'b1);
//-- 2. Significance_counter  --//
// 000: significance = 2   001: significance = 3   010: significance = 4   011: significance = 5  
// 100: significance = 6   101: significance = 7   110: significance = 8     
// Specify the significance idx


reg [3:0] input_significance_config;
always@(*) begin
    case(significance)
    3'd0: input_significance_config = 4'd2;
    3'd1: input_significance_config = 4'd3;
    3'd2: input_significance_config = 4'd4;
    3'd3: input_significance_config = 4'd5;
    3'd4: input_significance_config = 4'd6;
    3'd5: input_significance_config = 4'd7;
    3'd6: input_significance_config = 4'd8;
    default: input_significance_config = 4'd0;
    endcase
end

wire token_finish;
assign token_finish = (Significance_counter == input_significance_config-1'b1) && significance_finish;

wire SRAM_init_token_finish = (Significance_counter == input_significance_config-1'b1) && input_SRAM_wr_en && (Input_seg_counter == input_seg-1'b1);

// reuse as the input_addr_counter
always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Significance_counter <= 3'd0;
    end
    else if(SRAM_init) begin
        if(SRAM_init_token_finish) begin
            Significance_counter <= 3'd0;
        end
        else if((Input_seg_counter == input_seg-1'b1) && input_SRAM_wr_en) begin
            Significance_counter <= Significance_counter + 1'b1;
        end
        else begin
            Significance_counter <= Significance_counter;
        end
    end
    else if(processing) begin
		if (significance_finish_ext) begin
			Significance_counter <= Significance_counter;
		end
        else if ((Significance_counter == input_significance_config-1'b1) && significance_finish)
            Significance_counter <= 3'd0;
        else if(significance_finish)
            Significance_counter <= Significance_counter + 1'b1;
        else begin
            Significance_counter <= Significance_counter;
        end 
    end
    else begin
        Significance_counter <= 3'd0;
    end
end

//-- 3. N_round  --//
// 8 tokens process in parallel
// Specify the parallel processed token idx

// reuse as the input_init_buffer_counter

always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        N_round <= 8'd0;
    end
    else if(processing) begin
        if (significance_finish_ext) begin
			N_round <= N_round;
		end
        else if ((N_round == ntokens-1'b1) && token_finish)
            N_round <= 8'd0;
        else if(token_finish)
            N_round <= N_round + 1'b1;
        else begin
            N_round <= N_round;
        end 
    end
    else begin
        N_round <= 8'd0;
    end
end

assign input_addr_counter = Significance_counter*input_seg+Input_seg_counter;

always@(posedge clk or negedge rst_n) begin
if(!rst_n) begin
    input_SRAM_init_finish <= 1'b0;
end
else begin
    if(SRAM_init) begin
        if(SRAM_init_token_finish)
            input_SRAM_init_finish <= 1'b1;
        else
            input_SRAM_init_finish <= input_SRAM_init_finish;
    end
    else begin
        input_SRAM_init_finish <= 1'b0;
    end
end
end


always@(*) begin
	if(mode == 2'd1) begin
		sram_init_finish = input_SRAM_init_finish;
	end
	else begin
		sram_init_finish = input_SRAM_init_finish & weight_init_finish;
	end
end

always@(*) begin
	if(mode == 2'd2) processing_finish = 1'd0;
	else processing_finish = token_finish;
end

//-- 5. Phase_Counter  --//

//// ITSB0 phase counter
// combinational circuit //
wire Channel0_freeze;
assign Channel0_freeze = last_seg_freeze & ITSB1_compute; 

reg [3:0] ITSB0_Phase_counter_n;

assign ITSB0_compute = (accelerator_st == CS) || (accelerator_st == CW);
assign ITSB0_squeeze = (accelerator_st == SC) || (accelerator_st == SS);
assign ITSB0_wait = (accelerator_st == WC);


always @(*) begin
	if(Channel0_freeze) begin
        ITSB0_Phase_counter_n = ITSB0_Phase_counter;
        ITSB0_squeeze_finish = 1'b0;
        ITSB0_compute_finish = 1'b0;
    end
    else if(ITSB0_squeeze) begin
		if (significance_finish_ext) begin
			ITSB0_Phase_counter_n = ITSB0_Phase_counter;
            ITSB0_squeeze_finish = 1'b0;
            ITSB0_compute_finish = 1'b0;
		end 
		else if(ITSB0_Phase_counter==4'd2) begin
            ITSB0_Phase_counter_n = 0;
            ITSB0_squeeze_finish = 1'b1;
            ITSB0_compute_finish = 1'b0;
        end
        else if(ITSB0_Phase_counter==4'd0) begin
            ITSB0_Phase_counter_n = ITSB0_Phase_counter + 1'b1;
            ITSB0_squeeze_finish = 1'b0;
            ITSB0_compute_finish = 1'b0;
        end
        else begin
            ITSB0_Phase_counter_n = ITSB0_Phase_counter + 1'b1;
            ITSB0_squeeze_finish = 1'b0;
            ITSB0_compute_finish = 1'b0;
        end
    end
    else if(ITSB0_compute) begin
		if (significance_finish_ext) begin
			ITSB0_Phase_counter_n = ITSB0_Phase_counter;
            ITSB0_squeeze_finish = 1'b0;
            ITSB0_compute_finish = 1'b0;
		end 
        else if(EDN0<5'd4) begin          // note: EDN equls to the number of the effective digit - 1
            if(ITSB0_Phase_counter==4'd2) begin
                ITSB0_Phase_counter_n = 4'd0;
                ITSB0_squeeze_finish = 1'b0;
                ITSB0_compute_finish = 1'b1;
            end
            else begin
                ITSB0_Phase_counter_n = ITSB0_Phase_counter + 1'b1;
                ITSB0_squeeze_finish = 1'b0;
                ITSB0_compute_finish = 1'b0;
            end
        end
        else begin
            if(ITSB0_Phase_counter==EDN0-1'b1) begin
                ITSB0_Phase_counter_n = 4'd0;
                ITSB0_squeeze_finish = 1'b0;
                ITSB0_compute_finish = 1'b1;
            end
            else begin
                ITSB0_Phase_counter_n = ITSB0_Phase_counter + 1'b1;
                ITSB0_squeeze_finish = 1'b0;
                ITSB0_compute_finish = 1'b0;
            end
        end
    end
    else if(ITSB0_wait) begin
        ITSB0_Phase_counter_n = 4'd0;
        ITSB0_squeeze_finish = 1'b1;
        ITSB0_compute_finish = 1'b0;
    end
    else begin
        ITSB0_Phase_counter_n = 4'd0;
        ITSB0_squeeze_finish = 1'b0;
        ITSB0_compute_finish = 1'b0;
    end
end

always@(*) begin
if(ITSB0_compute)
    if(EDN0<5'd4) begin
        if(ITSB0_Phase_counter==4'd1) begin
            ITSB0_load = 1'b1;
            weight_load0 = 1'b1;
	        ITSB0_SRAM_en = 1'b1;
        end
        else if(ITSB0_Phase_counter==4'd2) begin
            ITSB0_load = 1'b0;
            weight_load0 = 1'b0;
	        ITSB0_SRAM_en = 1'b0;
        end
        else begin
            ITSB0_load = 1'b0;
            weight_load0 = 1'b0;
	        ITSB0_SRAM_en = 1'b1;
        end
    end 
    else begin
        if(ITSB0_Phase_counter==EDN0-2'd3) begin
            ITSB0_SRAM_en = 1'b1;
            ITSB0_load = 1'b0;
            weight_load0 = 1'b0;
        end
        else if(ITSB0_Phase_counter==EDN0-2'd2) begin
            ITSB0_SRAM_en = 1'b1;
            ITSB0_load = 1'b1;
            weight_load0 = 1'b1;
        end
        else if(ITSB0_Phase_counter==EDN0-1'd1) begin
            ITSB0_SRAM_en = 1'b0;
            ITSB0_load = 1'b0;
            weight_load0 = 1'b0;
        end
        else begin
            ITSB0_SRAM_en = 1'b0;
            ITSB0_load = 1'b0;
            weight_load0 = 1'b0;
        end
    end
else begin
    ITSB0_SRAM_en = 1'b0;
    ITSB0_load = 1'b0;
    weight_load0 = 1'b0;
end
end

// sequential circuit //
always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        ITSB0_Phase_counter <= 4'b0;
    end
    else begin
        ITSB0_Phase_counter <= ITSB0_Phase_counter_n;
    end
end

//// ITSB1 phase counter
// combinational circuit //
wire Channel1_freeze;
assign Channel1_freeze = last_seg_freeze & ITSB0_compute ; 

reg [`EDD_LAYER-1:0] ITSB1_Phase_counter_n;

assign ITSB1_compute = (accelerator_st == SC) || (accelerator_st == WC);
assign ITSB1_squeeze = (accelerator_st == CS) || (accelerator_st == SS);
assign ITSB1_wait = (accelerator_st == CW);

always @(*) begin
	if(Channel1_freeze) begin
        ITSB1_Phase_counter_n = ITSB1_Phase_counter;
        ITSB1_squeeze_finish = 1'b0;
        ITSB1_compute_finish = 1'b0;
    end
    else if(ITSB1_squeeze) begin
		if (significance_finish_ext) begin
			ITSB1_Phase_counter_n = ITSB1_Phase_counter;
            ITSB1_squeeze_finish = 1'b0;
            ITSB1_compute_finish = 1'b0;
		end 
        else if(ITSB1_Phase_counter==4'd2) begin
            ITSB1_Phase_counter_n = 1'b0;
            ITSB1_squeeze_finish = 1'b1;
            ITSB1_compute_finish = 1'b0;
        end
        else begin
            ITSB1_Phase_counter_n = ITSB1_Phase_counter + 1'b1;
            ITSB1_squeeze_finish = 1'b0;
            ITSB1_compute_finish = 1'b0;
        end
    end
    else if(ITSB1_compute) begin
		if (significance_finish_ext) begin
			ITSB1_Phase_counter_n = ITSB1_Phase_counter;
            ITSB1_squeeze_finish = 1'b0;
            ITSB1_compute_finish = 1'b0;
		end 
        else if(EDN1<5'd4) begin          // note: EDN equls to the number of the effective digit - 1
            if(ITSB1_Phase_counter==4'd2) begin
                ITSB1_Phase_counter_n = 4'd0;
                ITSB1_squeeze_finish = 1'b0;
                ITSB1_compute_finish = 1'b1;
            end
            else begin
                ITSB1_Phase_counter_n = ITSB1_Phase_counter + 1'b1;
                ITSB1_squeeze_finish = 1'b0;
                ITSB1_compute_finish = 1'b0;
            end
        end
        else begin
            if(ITSB1_Phase_counter==EDN1-1'b1) begin
                ITSB1_Phase_counter_n = 4'd0;
                ITSB1_squeeze_finish = 1'b0;
                ITSB1_compute_finish = 1'b1;
            end
            else begin
                ITSB1_Phase_counter_n = ITSB1_Phase_counter + 1'b1;
                ITSB1_squeeze_finish = 1'b0;
                ITSB1_compute_finish = 1'b0;
            end
        end
    end
    else if(ITSB1_wait) begin
        ITSB1_Phase_counter_n = 4'd0;
        ITSB1_squeeze_finish = 1'b1;
        ITSB1_compute_finish = 1'b0;
    end
    else begin
        ITSB1_Phase_counter_n = 4'd0;
        ITSB1_squeeze_finish = 1'b0;
        ITSB1_compute_finish = 1'b0;
    end
end

always@(*) begin
if(ITSB1_compute)
    if(EDN1<5'd4) begin
        if(ITSB1_Phase_counter==4'd1) begin
            ITSB1_load = 1'b1;
            weight_load1 = 1'b1;
			ITSB1_SRAM_en = 1'b1;
        end
        else if(ITSB1_Phase_counter==4'd2) begin
            ITSB1_load = 1'b0;
            weight_load1 = 1'b0;
			ITSB1_SRAM_en = 1'b0;
        end
        else begin
            ITSB1_load = 1'b0;
            weight_load1 = 1'b0;
			ITSB1_SRAM_en = 1'b1;
        end
    end 
    else begin
       if(ITSB1_Phase_counter==EDN1-2'd3) begin
            ITSB1_SRAM_en = 1'b1;
            ITSB1_load = 1'b0;
            weight_load1 = 1'b0;
        end
        else if(ITSB1_Phase_counter==EDN1-2'd2) begin
            ITSB1_SRAM_en = 1'b1;
            ITSB1_load = 1'b1;
            weight_load1 = 1'b1;
        end
        else if(ITSB1_Phase_counter==EDN1-1'd1) begin
            ITSB1_SRAM_en = 1'b0;
            ITSB1_load = 1'b0;
            weight_load1 = 1'b0;
        end
        else begin
            ITSB1_SRAM_en = 1'b0;
            ITSB1_load = 1'b0;
            weight_load1 = 1'b0;
        end
    end
    else begin
        ITSB1_SRAM_en = 1'b0;
        ITSB1_load = 1'b0;
        weight_load1 = 1'b0;
    end
end

// sequential circuit //
always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        ITSB1_Phase_counter <= 4'd0;
    end
    else begin
        ITSB1_Phase_counter <= ITSB1_Phase_counter_n;
    end
end

//-- 6. Poping_Counter  --//
wire ITSB0_not_waiting;
reg poping0_before_masking;
always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        poping0_before_masking <= 1'b0;
    end
    else if(EDN0==5'b0) begin
        poping0_before_masking <= 1'b0;
    end
    else if(ITSB0_squeeze && ITSB0_Phase_counter==4'd0 && (~significance_finish_ext)) begin
        poping0_before_masking <= 1'b1;
    end
    else if((Poping0_Counter == EDN0-1'b1 && ITSB0_not_waiting) | significance_finish_ext) begin
        poping0_before_masking <= 1'b0;
    end
    else begin
        poping0_before_masking <= poping0_before_masking;
    end
end

assign ITSB0_not_waiting = ITSB0_squeeze | ITSB0_compute;
assign poping0 = poping0_before_masking && ITSB0_not_waiting && (~Channel0_freeze);

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Poping0_Counter <= `EDD_LAYER'd0;
    end
    else begin
		if (significance_finish_ext | Channel0_freeze) begin
			Poping0_Counter <= Poping0_Counter;
		end 
        else if(poping0 && Poping0_Counter == EDN0-1'd1) begin
            Poping0_Counter <= `EDD_LAYER'd0;
        end
        else if(poping0) begin
            Poping0_Counter <= Poping0_Counter+1'd1;
        end
        else begin
            Poping0_Counter <= Poping0_Counter;
        end
    end
end

reg poping1_before_masking;
wire ITSB1_not_waiting;
always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        poping1_before_masking <= 1'd0;
    end
    else if(EDN1==5'd0) begin
        poping1_before_masking <= 1'd0;
    end
    else if(ITSB1_squeeze && ITSB1_Phase_counter==4'd0 && (~significance_finish_ext)) begin
        poping1_before_masking <= 1'd1;
    end
    else if((Poping1_Counter == EDN1-1'd1 && ITSB1_not_waiting) | significance_finish_ext) begin
        poping1_before_masking <= 1'd0;
    end
    else begin
        poping1_before_masking <= poping1_before_masking;
    end
end

assign ITSB1_not_waiting = ITSB1_squeeze || ITSB1_compute;
assign poping1 = poping1_before_masking && ITSB1_not_waiting && (~Channel1_freeze);

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Poping1_Counter <= `EDD_LAYER'd0;
    end
    else begin
        if (significance_finish_ext | Channel1_freeze) begin
			Poping1_Counter <= Poping1_Counter;
		end 
        else if( poping1 && (Poping1_Counter == EDN1-1'd1)) begin
            Poping1_Counter <= `EDD_LAYER'd0;
        end
        else if(poping1) begin
            Poping1_Counter <= Poping1_Counter+1'd1;
        end
        else begin
            Poping1_Counter <= Poping1_Counter;
        end
    end
end

always@(posedge clk or negedge rst_n) begin
if(!rst_n) begin
        EDN_e <= {(`EDD_LAYER+1){1'd0}};    
    end
    else begin
        if(weight_load1) begin
            EDN_e <= EDN0;
        end
        else if(weight_load0) begin
            EDN_e <= EDN1;
        end
        else begin
            EDN_e <= EDN_e;
        end
    end
end

assign Wait1_Exception = (EDN_e == 5'd4) & (weight_load0 | weight_load1);
assign EDN1_Exception = (EDN_e == 5'd1);

assign ITSB0_poping_finish = ITSB0_compute & (~poping0);
assign ITSB1_poping_finish = ITSB1_compute & (~poping1);
/////////////////------------------------------------------------/////////////////////
/////////////////////////////  [4]. control signal ////////////////////////////
/////////////////------------------------------------------------////////////////////
wire input_token_counter_reset;
assign input_token_counter_reset = (input_token_addr == (input_significance_config * input_seg-1'b1));

always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        input_token_addr <= {`INPUT_SRAM_ADDR{1'd0}};
    end
    else if(processing)
		if(input_token_counter_reset && ITS_accumulate_finish) begin
			input_token_addr <= {`INPUT_SRAM_ADDR{1'd0}};
		end
        else if(ITS_accumulate_finish) begin
            input_token_addr <= input_token_addr + 1'd1;
		end
        else begin
            input_token_addr <= input_token_addr;
        end 
    else begin
        input_token_addr <= {`INPUT_SRAM_ADDR{1'd0}};
    end
end

// decode_start signal is the load_ITS pulse delayed for 2clks
//wire ITSB0_decode_start;
//assign ITSB0_decode_start = (accelerator_st == SC)&&(ITSB0_Phase_counter==4'd2);
//wire ITSB1_decode_start;
//assign ITSB1_decode_start = (accelerator_st == CS)&&(ITSB1_Phase_counter==4'd2);

//assign decode_start = ITSB0_decode_start | ITSB1_decode_start;

assign effective_addr = {`EDD_LAYER'd15, `EDD_LAYER'd14, `EDD_LAYER'd13, `EDD_LAYER'd12, `EDD_LAYER'd11, `EDD_LAYER'd10, `EDD_LAYER'd9, `EDD_LAYER'd8, 
                         `EDD_LAYER'd7, `EDD_LAYER'd6, `EDD_LAYER'd5, `EDD_LAYER'd4, `EDD_LAYER'd3, `EDD_LAYER'd2, `EDD_LAYER'd1, `EDD_LAYER'd0 
                        };

assign MSD_processing = (Significance_counter == 3'd0) & (~(Input_seg_counter == input_seg-1'b1)) & (~(Input_seg_counter == input_seg-2'd2));

// accumulation_finish behavior

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        significance_finish_delay_1clk <= 1'd0;
    end
    else begin
        significance_finish_delay_1clk <= significance_finish;
    end
end

// quantizer_hand_shake synchronization

reg [2:0] quantizer_hand_shake_sync;
always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
		quantizer_hand_shake_sync <= 3'd0;
	end
	else begin
		quantizer_hand_shake_sync <= {quantizer_hand_shake_sync[1:0], quantizer_hand_shake};
	end
end

assign quantizer_hand_shake_pulse = quantizer_hand_shake_sync[1] & (~quantizer_hand_shake_sync[2]);

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        accumulation_finish <= 1'd0;
    end
    else begin
		if(significance_finish_delay_1clk) begin
			accumulation_finish <= 1'd1;
		end
		else if(mode == 2'd2) begin
			accumulation_finish <= 1'd0;
		end
		else if(quantizer_hand_shake_pulse) begin
			accumulation_finish <= 1'd0;
		end
		else begin
			accumulation_finish <= accumulation_finish;
		end
    end
end

// last_digit behavior
assign last_digit = (Significance_counter == input_significance_config-1);

// compute_en behavior
assign compute_en = (ITSB0_compute | ITSB1_compute) & second_round_bubble;

// EDA_FIFO_loading behavior
assign EDA_FIFO_loading0 = ITSB0_squeeze & (ITSB0_Phase_counter==4'd0) & first_round_bubble;
assign EDA_FIFO_loading1 = ITSB1_squeeze & (ITSB1_Phase_counter==4'd0);

/////////////////------------------------------------------------/////////////////////
/////////////////////////////  [5]. EDA SRAM controller ////////////////////////////
/////////////////------------------------------------------------////////////////////
wire sign_wr;
wire sign_wr_ext;

// write in the signbit during the most significance digit processing
always@(*) begin
if(MSD_processing) 
    if(sign_wr_ext) EDA0_SRAM_wr_en = 1'd1;
    else EDA0_SRAM_wr_en = 1'd0;
else
    EDA0_SRAM_wr_en = 1'd0;
end

always@(*) begin
if(MSD_processing) 
    if(sign_wr_ext) EDA1_SRAM_wr_en = 1'd1;
    else EDA1_SRAM_wr_en = 1'd0;
else
    EDA1_SRAM_wr_en = 1'd0;
end

always@(*) begin
if(MSD_processing)
    EDA0_SRAM_rd_en = 1'd0;
else
    EDA0_SRAM_rd_en = ITSB0_SRAM_en | ITSB1_SRAM_en;
end

always@(*) begin
if(MSD_processing)
    EDA1_SRAM_rd_en = 1'd0;
else
    EDA1_SRAM_rd_en = ITSB0_SRAM_en | ITSB1_SRAM_en;
end

reg [`EDA_SIGN_SRAM_SUB_ADDR-1:0] EDA_wr_sign_sub_addr;
reg [`EDA_SRAM_ADDR-1:0] EDA0_wr_EDA_sub_addr;
reg [`EDA_SRAM_ADDR-1:0] EDA1_wr_EDA_sub_addr;
reg [`EDA_SIGN_SRAM_SUB_ADDR-1:0] EDA_rd_sign_sub_addr;
reg [`EDA_SRAM_ADDR-1:0] EDA0_rd_EDA_sub_addr;
reg [`EDA_SRAM_ADDR-1:0] EDA1_rd_EDA_sub_addr;

assign sign_wr = ITSB0_load | ITSB1_load;

reg sign_wr_d1;
always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
		sign_wr_d1 <= 1'd0;
	end
	else begin
		sign_wr_d1 <= sign_wr;
	end
end

assign sign_wr_ext = sign_wr_d1 | sign_wr;

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        EDA_wr_sign_sub_addr <= `EDA_SIGN_SRAM_SUB_ADDR'd0;
        EDA_rd_sign_sub_addr <= `EDA_SIGN_SRAM_SUB_ADDR'd0;
    end
    else begin
        if(MSD_processing) begin
			if((EDA_wr_sign_sub_addr == input_seg - 1'd1) && sign_wr_d1) begin
				EDA_wr_sign_sub_addr <= `EDA_SIGN_SRAM_SUB_ADDR'd0;
			end
            else if(sign_wr_d1) begin
                EDA_wr_sign_sub_addr <= EDA_wr_sign_sub_addr + 1'd1;
            end
            else begin
                EDA_wr_sign_sub_addr <= EDA_wr_sign_sub_addr;
            end
            EDA_rd_sign_sub_addr <= `EDA_SIGN_SRAM_SUB_ADDR'd0;
        end
        else begin
            EDA_wr_sign_sub_addr <= 0;
			if((EDA_rd_sign_sub_addr == input_seg - 1'd1) && sign_wr_d1) begin
				EDA_rd_sign_sub_addr <= `EDA_SIGN_SRAM_SUB_ADDR'd0;
			end
            else if(sign_wr_d1) begin
                EDA_rd_sign_sub_addr <= EDA_rd_sign_sub_addr + 1'd1;
            end
            else begin
                EDA_rd_sign_sub_addr <= EDA_rd_sign_sub_addr;
            end
        end
    end
end

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        EDA0_wr_EDA_sub_addr <= `EDA_SRAM_ADDR'd0;
        EDA0_rd_EDA_sub_addr <= `EDA_SRAM_ADDR'd0;
    end
    else begin
        if(first_weight_column_produce) begin
            if(EDA_FIFO_loading0) begin
                EDA0_wr_EDA_sub_addr <= EDA0_wr_EDA_sub_addr + 1'd1;
            end
            else begin
                EDA0_wr_EDA_sub_addr <= EDA0_wr_EDA_sub_addr;
            end
            EDA0_rd_EDA_sub_addr <= `EDA_SRAM_ADDR'd0;
        end
        else begin
            EDA0_wr_EDA_sub_addr <= `EDA_SRAM_ADDR'd0;
            if(EDA_FIFO_loading0) begin
                EDA0_rd_EDA_sub_addr <= EDA0_rd_EDA_sub_addr + 1'd1;
            end
            else begin
                EDA0_rd_EDA_sub_addr <= EDA0_rd_EDA_sub_addr;
            end
        end
    end
end

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        EDA1_wr_EDA_sub_addr <= `EDA_SRAM_ADDR'd0;
        EDA1_rd_EDA_sub_addr <= `EDA_SRAM_ADDR'd0;
    end
    else begin
        if(first_weight_column_produce) begin
            if(EDA_FIFO_loading1) begin
                EDA1_wr_EDA_sub_addr <= EDA1_wr_EDA_sub_addr + 1'd1;
            end
            else begin
                EDA1_wr_EDA_sub_addr <= EDA1_wr_EDA_sub_addr;
            end
            EDA1_rd_EDA_sub_addr <= `EDA_SRAM_ADDR'd0;
        end
        else begin
            EDA1_wr_EDA_sub_addr <= `EDA_SRAM_ADDR'd0;
            if(EDA_FIFO_loading1) begin
                EDA1_rd_EDA_sub_addr <= EDA1_rd_EDA_sub_addr + 1'd1;
            end
            else begin
                EDA1_rd_EDA_sub_addr <= EDA1_rd_EDA_sub_addr;
            end
        end
    end
end

always@(*) begin
    if(sign_wr_ext && MSD_processing) begin
        EDA0_wr_addr = {`EDA_SIGN_BASE_ADDR'b111, EDA_wr_sign_sub_addr};
		EDA1_wr_addr = {`EDA_SIGN_BASE_ADDR'b111, EDA_wr_sign_sub_addr};
        EDA0_rd_addr = `EDA_SRAM_ADDR'd0;
        EDA1_rd_addr = `EDA_SRAM_ADDR'd0;
    end
	else if(input_SRAM_en) begin
        EDA0_wr_addr = `EDA_SRAM_ADDR'd0;
		EDA1_wr_addr = `EDA_SRAM_ADDR'd0;
        EDA0_rd_addr = {`EDA_SIGN_BASE_ADDR'b111, EDA_rd_sign_sub_addr};
        EDA1_rd_addr = {`EDA_SIGN_BASE_ADDR'b111, EDA_rd_sign_sub_addr};
	end
    else begin
        EDA0_wr_addr = EDA0_wr_EDA_sub_addr;
        EDA0_rd_addr = EDA0_rd_EDA_sub_addr;
        EDA1_wr_addr = EDA1_wr_EDA_sub_addr;
        EDA1_rd_addr = EDA1_rd_EDA_sub_addr;
    end
end

assign input_SRAM_en = ITSB0_SRAM_en | ITSB1_SRAM_en;


endmodule

