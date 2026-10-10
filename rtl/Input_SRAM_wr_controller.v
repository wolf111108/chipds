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


module Input_SRAM_wr_controller(
    input clk,
    input rst_n,
    input SRAM_init,
	input input_SRAM_init_finish,
    input sram_input_valid,
	input [256-1:0] input_SRAM_wr_data,
	
	output input_SRAM_wr_en,
	output input_counter_update,
    output reg [256-1:0] input_SRAM_wr_data_sync
    );
    

// synchronizer
reg [2:0] sram_input_valid_sync;

wire sram_input_valid_sync_pulse;

always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
		sram_input_valid_sync <= 3'd0;
	end
	else begin
		sram_input_valid_sync <= {sram_input_valid_sync[1:0], sram_input_valid};
	end
end

assign sram_input_valid_sync_pulse = sram_input_valid_sync[1] & (~sram_input_valid_sync[2]);

reg input_SRAM_wr_en_d;

always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
		input_SRAM_wr_en_d <= 1'd0;
	end
	else begin
		if(SRAM_init && (!input_SRAM_init_finish) && sram_input_valid_sync_pulse) begin
			input_SRAM_wr_en_d <= 1'd1;
		end
		else begin 
			input_SRAM_wr_en_d <= 1'd0;
		end		
	end
end

reg [1:0] input_SRAM_wr_en_d1;
assign input_counter_update = input_SRAM_wr_en_d1[1];

always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
		input_SRAM_wr_en_d1 <= 2'd0;
	end
	else begin
		input_SRAM_wr_en_d1 <= { input_SRAM_wr_en_d1[0], input_SRAM_wr_en_d };
	end
end

assign input_SRAM_wr_en = input_SRAM_wr_en_d1[1] | input_SRAM_wr_en_d1[0] | input_SRAM_wr_en_d;


always@(posedge clk or negedge rst_n) begin
	if(!rst_n) begin
		input_SRAM_wr_data_sync <= 256'd0;
	end
	else begin
		if(sram_input_valid_sync_pulse) begin
			input_SRAM_wr_data_sync <= input_SRAM_wr_data;
		end
		else begin
			input_SRAM_wr_data_sync <= input_SRAM_wr_data_sync;
		end
	end
end

endmodule
