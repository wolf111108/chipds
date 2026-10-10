`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/11/12 10:02:13
// Design Name: 
// Module Name: EDA_generator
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


module EDN_generator(
    input clk,
    input rst_n,
    
	input ITSB0_compute_finish,
	input ITSB1_compute_finish,
    input [`EDD_LAYER+1-1:0] Digit_sparsity0,
    input [`EDD_LAYER+1-1:0] Digit_sparsity1,
    output reg [`EDD_LAYER+1-1:0] EDN0,
    output reg [`EDD_LAYER+1-1:0] EDN1
    );
    
    reg [`EDD_LAYER+1-1:0] EDN0_next;   
    always@(*) begin
        EDN0_next = {Digit_sparsity0[4],~Digit_sparsity0[3:0]} + 1'd1;
    end
        
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            EDN0 <= 0;
        end
        else begin
			if(ITSB0_compute_finish) begin
            	EDN0 <= EDN0_next;
			end
			else begin
				EDN0 <= EDN0;
			end
        end
    end
    
    reg [`EDD_LAYER+1-1:0] EDN1_next;  
    always@(*) begin
        EDN1_next = {Digit_sparsity1[4],~Digit_sparsity1[3:0]} + 1'd1;
    end
    
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            EDN1 <= 0;
        end
        else begin
			if(ITSB1_compute_finish) begin
            	EDN1 <= EDN1_next;
			end
			else begin
				EDN1 <= EDN1;
			end
        end
    end
endmodule
