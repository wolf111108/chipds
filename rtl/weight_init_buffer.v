`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/11/16 17:26:45
// Design Name: 
// Module Name: weight_init_buffer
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

module weight_init_buffer(
    input clk,
    input rst_n,
    input [16-1:0] weight_SRAM_init_data,
    input SRAM_init,
    input sram_input_en,
    input sram_init_finish,
    output reg [256-1:0] weight_SRAM_wr_data,
    output reg weight_bank0_valid,
    output reg weight_bank1_valid,
    output reg weight_bank2_valid,
    output reg weight_bank3_valid
    );
    
	reg [3:0] weight_init_counter;
	always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_init_counter <= 4'd0;
        end
        else begin
            if(SRAM_init) begin
                if(sram_init_finish) begin
                    weight_init_counter <= 4'd0;
                end	
                else if(weight_init_counter == 4'd15) begin
                    weight_init_counter <= 4'd0;
                end
                else if(sram_input_en) begin
                    weight_init_counter <= weight_init_counter + 1'b1;
                end
                else begin
                    weight_init_counter <= weight_init_counter;
                end
            end
            else begin
                weight_init_counter <= 4'd0;
            end
        end
    end

    reg [1:0] weight_buffer_bank_sel;
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_buffer_bank_sel <= 1'd0;
        end
        else if(weight_init_counter==4'd15) begin
            weight_buffer_bank_sel <= weight_buffer_bank_sel + 1'd1;
        end
        else begin
            weight_buffer_bank_sel <= weight_buffer_bank_sel;
        end
    end  
    
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            weight_SRAM_wr_data <= 256'd0;
        end
        else begin
            if(sram_input_en) begin
                case(weight_init_counter) 
                4'd0: weight_SRAM_wr_data[0*16+:16] <= weight_SRAM_init_data;
                4'd1: weight_SRAM_wr_data[1*16+:16] <= weight_SRAM_init_data;
                4'd2: weight_SRAM_wr_data[2*16+:16] <= weight_SRAM_init_data;
                4'd3: weight_SRAM_wr_data[3*16+:16] <= weight_SRAM_init_data;
                4'd4: weight_SRAM_wr_data[4*16+:16] <= weight_SRAM_init_data;
                4'd5: weight_SRAM_wr_data[5*16+:16] <= weight_SRAM_init_data;
                4'd6: weight_SRAM_wr_data[6*16+:16] <= weight_SRAM_init_data;
                4'd7: weight_SRAM_wr_data[7*16+:16] <= weight_SRAM_init_data;
                4'd8: weight_SRAM_wr_data[8*16+:16] <= weight_SRAM_init_data;
                4'd9: weight_SRAM_wr_data[9*16+:16] <= weight_SRAM_init_data;
                4'd10: weight_SRAM_wr_data[10*16+:16] <= weight_SRAM_init_data;
                4'd11: weight_SRAM_wr_data[11*16+:16] <= weight_SRAM_init_data;
                4'd12: weight_SRAM_wr_data[12*16+:16] <= weight_SRAM_init_data;
                4'd13: weight_SRAM_wr_data[13*16+:16] <= weight_SRAM_init_data;
                4'd14: weight_SRAM_wr_data[14*16+:16] <= weight_SRAM_init_data;
                4'd15: weight_SRAM_wr_data[15*16+:16] <= weight_SRAM_init_data;
                //default: weight_SRAM_wr_data <= weight_SRAM_init_data;
                endcase
            end
            else begin
                weight_SRAM_wr_data <= 256'd0;
            end
        end
    end
    
    always@(posedge clk or negedge rst_n) begin
		if(!rst_n) begin
		    weight_bank0_valid <= 1'b0;
		    weight_bank1_valid <= 1'b0;
		    weight_bank2_valid <= 1'b0;
		    weight_bank3_valid <= 1'b0;
		end
		else begin
			case(weight_buffer_bank_sel)
				2'd0: begin
					weight_bank0_valid <= (weight_init_counter	==4'd15);
				 	weight_bank1_valid <= 1'b0;
					weight_bank2_valid <= 1'b0;
				    weight_bank3_valid <= 1'b0;
				end
				2'd1: begin
					weight_bank0_valid <= 1'b0;
					weight_bank1_valid <= (weight_init_counter==4'd15);
					weight_bank2_valid <= 1'b0;
				    weight_bank3_valid <= 1'b0;
				end
				2'd2: begin
					weight_bank0_valid <= 1'b0;
					weight_bank1_valid <= 1'b0;
					weight_bank2_valid <= (weight_init_counter==4'd15);
				    weight_bank3_valid <= 1'b0;
				end
				2'd3: begin
					weight_bank0_valid <= 1'b0;
					weight_bank1_valid <= 1'b0;
					weight_bank2_valid <= 1'b0;
				    weight_bank3_valid <= (weight_init_counter==4'd15);
				end
			endcase
		end
    end
    
endmodule

