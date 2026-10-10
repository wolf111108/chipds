`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/11/16 09:16:28
// Design Name: 
// Module Name: Weight_SRAM_controller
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


module Weight_SRAM_controller(
    input clk,
    input rst_n,
    input processing,
    input poping0,
    input poping1,
    input weight_loading_finish,
	input weight_load_st,
    input [`EDD_LAYER-1:0] effective_addr0,
    input [`EDD_LAYER-1:0] effective_addr1,
    input Wait1_Exception,
	input EDN1_Exception,
    input [`EDD_LAYER+1-1:0] EDN_e,
	input [5:0] input_seg,
	input second_round_bubble,
    input weight_load0,
    input weight_load1,

    input [9:0] feature_num,

    // from Weight_init_buffer
    input weight_bank0_valid,
    input weight_bank1_valid,
    input weight_bank2_valid,
    input weight_bank3_valid,
    input [256-1:0] weight_SRAM_wr_data,

    output reg weight_branch_select,
    output weight_bank0_wr_en,
    output weight_bank1_wr_en,
	output weight_bank2_wr_en,
    output weight_bank3_wr_en,
    output reg [256-1:0] weight_SRAM_wr_data_sync,
    output reg [9:0] Weight_wr_addr,
    
    output reg weight_init_finish,
    output reg Weight_SRAM_rd_en,
    output reg [`WEIGHT_SRAM_ADDR-1:0] Weight_addr
    );
    
    // synchronizer
    reg [2:0] weight_bank0_valid_sync;

    wire weight_bank0_valid_sync_pulse;
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_bank0_valid_sync <= 3'd0;
        end
        else begin
            weight_bank0_valid_sync <= {weight_bank0_valid_sync[1:0], weight_bank0_valid};
        end
    end

    assign weight_bank0_valid_sync_pulse = weight_bank0_valid_sync[1] & (~weight_bank0_valid_sync[2]);

    // synchronizer
    reg [2:0] weight_bank1_valid_sync;

    wire weight_bank1_valid_sync_pulse;
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_bank1_valid_sync <= 3'd0;
        end
        else begin
            weight_bank1_valid_sync <= {weight_bank1_valid_sync[1:0], weight_bank1_valid};
        end
    end

    assign weight_bank1_valid_sync_pulse = weight_bank1_valid_sync[1] & (~weight_bank1_valid_sync[2]);

	// synchronizer
    reg [2:0] weight_bank2_valid_sync;

    wire weight_bank2_valid_sync_pulse;
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_bank2_valid_sync <= 3'd0;
        end
        else begin
            weight_bank2_valid_sync <= {weight_bank2_valid_sync[1:0], weight_bank2_valid};
        end
    end

    assign weight_bank2_valid_sync_pulse = weight_bank2_valid_sync[1] & (~weight_bank2_valid_sync[2]);

	// synchronizer
    reg [2:0] weight_bank3_valid_sync;

    wire weight_bank3_valid_sync_pulse;
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_bank3_valid_sync <= 3'd0;
        end
        else begin
            weight_bank3_valid_sync <= {weight_bank3_valid_sync[1:0], weight_bank3_valid};
        end
    end

    assign weight_bank3_valid_sync_pulse = weight_bank3_valid_sync[1] & (~weight_bank3_valid_sync[2]);

    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_SRAM_wr_data_sync <= 256'd0;
        end
        else begin
            if(weight_bank0_valid_sync_pulse | weight_bank1_valid_sync_pulse | weight_bank2_valid_sync_pulse | weight_bank3_valid_sync_pulse) begin
                weight_SRAM_wr_data_sync <= weight_SRAM_wr_data;
            end
            else begin
                weight_SRAM_wr_data_sync <= weight_SRAM_wr_data_sync;
            end
        end
    end

	reg [2:0] weight_bank0_wr_en_d1;

    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_bank0_wr_en_d1 <= 3'd0;
        end
        else begin
            weight_bank0_wr_en_d1 <= { weight_bank0_wr_en_d1[1], weight_bank0_wr_en_d1[0], weight_bank0_valid_sync_pulse };
        end
    end
	assign weight_bank0_wr_en = weight_bank0_wr_en_d1[2] | weight_bank0_wr_en_d1[1] | weight_bank0_wr_en_d1[0];

	reg [2:0] weight_bank1_wr_en_d1;
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_bank1_wr_en_d1 <= 3'd0;
        end
        else begin
            weight_bank1_wr_en_d1 <= { weight_bank1_wr_en_d1[1], weight_bank1_wr_en_d1[0], weight_bank1_valid_sync_pulse };
        end
    end
	assign weight_bank1_wr_en = weight_bank1_wr_en_d1[2] | weight_bank1_wr_en_d1[1] | weight_bank1_wr_en_d1[0];

	reg [2:0] weight_bank2_wr_en_d1;
	always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_bank2_wr_en_d1 <= 1'd0;
        end
        else begin
            weight_bank2_wr_en_d1 <= { weight_bank2_wr_en_d1[1], weight_bank2_wr_en_d1[0], weight_bank2_valid_sync_pulse };
        end
    end
	assign weight_bank2_wr_en = weight_bank2_wr_en_d1[2] | weight_bank2_wr_en_d1[1] | weight_bank2_wr_en_d1[0];

	reg [2:0] weight_bank3_wr_en_d1;
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_bank3_wr_en_d1 <= 1'd0;
        end
        else begin
            weight_bank3_wr_en_d1 <= { weight_bank3_wr_en_d1[1], weight_bank3_wr_en_d1[0], weight_bank3_valid_sync_pulse };
        end
    end
	assign weight_bank3_wr_en = weight_bank3_wr_en_d1[2] | weight_bank3_wr_en_d1[1] | weight_bank3_wr_en_d1[0];


    always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Weight_wr_addr <= 10'd0;
        weight_init_finish <= 1'd0;
    end
    else begin
        if(weight_load_st) begin
            //mod by gxli{
            //if(Weight_wr_addr == feature_num-1'd1) begin
            if( (Weight_wr_addr == feature_num-1'd1) && weight_bank3_wr_en_d1[0]) begin
            //}
                Weight_wr_addr <= 10'd0;
                weight_init_finish <= 1'd1;
            end
            else if(weight_bank3_wr_en_d1[0]) begin
                Weight_wr_addr <= Weight_wr_addr + 1'd1;
                weight_init_finish <= weight_init_finish;
            end
            else begin
                Weight_wr_addr <= Weight_wr_addr;
                weight_init_finish <= weight_init_finish;
            end
        end
        else begin
            Weight_wr_addr <= 10'd0;
            weight_init_finish <= 1'd0;
        end
    end
    end


reg [5:0] weight_addr_seg_counter;
reg [`EDD_LAYER-1:0] Weight_addr_branch0_reg0;
reg [`EDD_LAYER-1:0] Weight_addr_branch0_reg1;
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Weight_addr_branch0_reg0 <= `EDD_LAYER'd0;
        Weight_addr_branch0_reg1 <= `EDD_LAYER'd0;
    end
    else begin
        if(poping0) begin
            Weight_addr_branch0_reg0 <= effective_addr0;
            Weight_addr_branch0_reg1 <= Weight_addr_branch0_reg0;
        end
        else begin
            Weight_addr_branch0_reg0 <= Weight_addr_branch0_reg0;
            Weight_addr_branch0_reg1 <= Weight_addr_branch0_reg1;
        end
    end
end

wire weight_load_counter_update;
assign weight_load_counter_update = weight_load0 | weight_load1;


always @(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        weight_addr_seg_counter <= 0;
    end
	else begin
		if((weight_addr_seg_counter == input_seg-1'b1) && weight_load_counter_update) begin
			weight_addr_seg_counter <= 0;
		end
		else if(weight_load_counter_update && second_round_bubble) begin
		    weight_addr_seg_counter <= weight_addr_seg_counter + 1'b1;
		end
		else begin
		    weight_addr_seg_counter <= weight_addr_seg_counter;
		end 
    end
end

reg [1:0] weight_loading_finish_d1;
wire weight_loading_finish_ext;
always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
		weight_loading_finish_d1 <= 2'd0;
	end
	else begin
		weight_loading_finish_d1 <= {weight_loading_finish_d1[0], weight_loading_finish};
	end
end
assign weight_loading_finish_ext = weight_loading_finish | weight_loading_finish_d1[0] | weight_loading_finish_d1[1];
wire weight_loading_finish_ext_d1;
assign weight_loading_finish_ext_d1 = weight_loading_finish | weight_loading_finish_d1[0];

reg [`EDD_LAYER-1:0] Weight_load_Counter;
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Weight_load_Counter <= `EDD_LAYER'd0;
    end
    else begin
        if(processing) begin
            if(weight_loading_finish_ext) begin
                Weight_load_Counter <= Weight_load_Counter;
            end
            else if(weight_load_counter_update) begin
                Weight_load_Counter <= `EDD_LAYER'd0;
            end
            else if(EDN_e == {(`EDD_LAYER+1){1'd0}}) begin
                Weight_load_Counter <= Weight_load_Counter;
            end
            else if(Weight_load_Counter == (EDN_e - 1'b1)) begin
                Weight_load_Counter <= Weight_load_Counter;
            end
            else begin
                Weight_load_Counter <= Weight_load_Counter + 1'd1;
            end
        end
        else begin
            Weight_load_Counter <= `EDD_LAYER'd0;
        end
    end
end

always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Weight_SRAM_rd_en <= 1'd0;
    end
    else begin
        if(processing) begin
            if(weight_loading_finish_ext_d1) begin
                Weight_SRAM_rd_en <= 1'd0;
            end
            else if(weight_load_counter_update) begin
                Weight_SRAM_rd_en <= 1'd1;
            end
            else if(EDN_e == {(`EDD_LAYER+1){1'd0}}) begin
                Weight_SRAM_rd_en <= 1'd0;
            end
            else if(Weight_load_Counter == (EDN_e - 1'b1)) begin
                Weight_SRAM_rd_en <= 1'd0;
            end
            else begin
                Weight_SRAM_rd_en <= 1'd1;
            end
        end
        else begin
            Weight_SRAM_rd_en <= 1'd0;
        end
    end
end

// weight_branch_select signal behavior ---
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        weight_branch_select <= 1'd0;
    end
    else begin
        if(weight_load1) begin
            weight_branch_select <= 1'd0;
        end
        else if(weight_load0) begin
            weight_branch_select <= 1'd1;
        end
        else begin
            weight_branch_select <= weight_branch_select;
        end
    end
end

reg [`EDD_LAYER-1:0] Weight_addr_branch1_reg0;
reg [`EDD_LAYER-1:0] Weight_addr_branch1_reg1;
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Weight_addr_branch1_reg0 <= `EDD_LAYER'd0;
        Weight_addr_branch1_reg1 <= `EDD_LAYER'd0;
    end
    else begin
        if(poping1) begin
            Weight_addr_branch1_reg0 <= effective_addr1;
            Weight_addr_branch1_reg1 <= Weight_addr_branch1_reg0;
        end
        else begin
            Weight_addr_branch1_reg0 <= Weight_addr_branch1_reg0;
            Weight_addr_branch1_reg1 <= Weight_addr_branch1_reg1;
        end
    end
end

reg poping0_d1;
reg poping1_d1;
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        poping0_d1 <= 1'd0;
        poping1_d1 <= 1'd0;
    end
    else begin
        poping0_d1 <= poping0;
        poping1_d1 <= poping1;
    end
end


reg Wait1_Exception_d1;
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        Wait1_Exception_d1 <= 1'd0;
    end
    else begin
        Wait1_Exception_d1 <= Wait1_Exception;
    end
end

always@(*) begin
    if(weight_branch_select) begin
        if(Wait1_Exception_d1) begin
		    Weight_addr = {weight_addr_seg_counter, Weight_addr_branch1_reg1};
        end
		else if(poping1_d1) begin
			Weight_addr = {weight_addr_seg_counter, Weight_addr_branch1_reg0};
		end
		else begin
			if(Weight_load_Counter==`EDD_LAYER'd0 && EDN1_Exception) begin
				Weight_addr = {weight_addr_seg_counter, Weight_addr_branch1_reg0};
			end
		    else if(Weight_load_Counter==`EDD_LAYER'd0) begin
		        Weight_addr = {weight_addr_seg_counter, Weight_addr_branch1_reg1};
		    end
		    else begin
		        Weight_addr = {weight_addr_seg_counter, Weight_addr_branch1_reg0};
		    end
		end
    end
    else begin
        if(Wait1_Exception_d1) begin
		    Weight_addr = {weight_addr_seg_counter, Weight_addr_branch0_reg1};
        end
		else if(poping0_d1) begin
			Weight_addr = {weight_addr_seg_counter, Weight_addr_branch0_reg0};
		end
		else begin
			if(Weight_load_Counter==`EDD_LAYER'd0 && EDN1_Exception) begin
				Weight_addr = {weight_addr_seg_counter, Weight_addr_branch0_reg0};
			end
		    else if(Weight_load_Counter==`EDD_LAYER'd0) begin
		        Weight_addr = {weight_addr_seg_counter, Weight_addr_branch0_reg1};
		    end
		    else begin
		        Weight_addr = {weight_addr_seg_counter, Weight_addr_branch0_reg0};
		    end
		end
    end
end



endmodule
