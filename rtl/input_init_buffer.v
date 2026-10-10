//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/11/16 17:26:27
// Design Name: 
// Module Name: input_init_buffer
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


module input_init_buffer(
    input clk,
    input rst_n,
    input [16-1:0] input_SRAM_init_data,
    input sram_input_en,
    input SRAM_init,
	input sram_init_finish,
	output reg sram_input_valid,
    output reg [256-1:0] input_SRAM_wr_data
    );
    
	reg [3:0] input_init_counter;
	always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            input_init_counter <= 4'd0;
        end
        else begin
            if(SRAM_init) begin
                if(sram_init_finish) begin
                    input_init_counter <= 4'd0;
                end	
                else if(input_init_counter == 4'd15) begin
                    input_init_counter <= 4'd0;
                end
                else if(sram_input_en) begin
                    input_init_counter <= input_init_counter + 1'b1;
                end
                else begin
                    input_init_counter <= input_init_counter;
                end
            end
            else begin
                input_init_counter <= 4'd0;
            end
        end
    end

	always@(posedge clk or negedge rst_n) begin
		if(!rst_n) begin
			sram_input_valid <= 1'd0;
		end
		else begin
			if(input_init_counter == 4'd15) begin
				sram_input_valid <= 1'd1;
			end
			else  begin
				sram_input_valid <= 1'd0;
			end
		end
	end


    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            input_SRAM_wr_data <= 256'd0;
        end
        else begin
            if(sram_input_en) begin
                case(input_init_counter) 
                4'd0: input_SRAM_wr_data[0*16+:16] <= input_SRAM_init_data;
                4'd1: input_SRAM_wr_data[1*16+:16] <= input_SRAM_init_data;
                4'd2: input_SRAM_wr_data[2*16+:16] <= input_SRAM_init_data;
                4'd3: input_SRAM_wr_data[3*16+:16] <= input_SRAM_init_data;
                4'd4: input_SRAM_wr_data[4*16+:16] <= input_SRAM_init_data;
                4'd5: input_SRAM_wr_data[5*16+:16] <= input_SRAM_init_data;
                4'd6: input_SRAM_wr_data[6*16+:16] <= input_SRAM_init_data;
                4'd7: input_SRAM_wr_data[7*16+:16] <= input_SRAM_init_data;
                4'd8: input_SRAM_wr_data[8*16+:16] <= input_SRAM_init_data;
                4'd9: input_SRAM_wr_data[9*16+:16] <= input_SRAM_init_data;
                4'd10: input_SRAM_wr_data[10*16+:16] <= input_SRAM_init_data;
                4'd11: input_SRAM_wr_data[11*16+:16] <= input_SRAM_init_data;
                4'd12: input_SRAM_wr_data[12*16+:16] <= input_SRAM_init_data;
                4'd13: input_SRAM_wr_data[13*16+:16] <= input_SRAM_init_data;
                4'd14: input_SRAM_wr_data[14*16+:16] <= input_SRAM_init_data;
                4'd15: input_SRAM_wr_data[15*16+:16] <= input_SRAM_init_data;
                endcase
            end
            else begin
                input_SRAM_wr_data <= input_SRAM_wr_data;
            end
        end
    end
    
endmodule
