`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/11/01 14:53:06
// Design Name: 
// Module Name: Input_token_SRAM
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


module quantizer(
	input clk,
	input rst_n,
	input [`p*`PE_OUT*`b-1:0] output_from_DAA,
	input out_valid,
	output reg hand_shake_d1,

	output reg quantization_out,
	output reg [`PE_OUT-1:0] Q_out
    );
 
	reg [`p*`PE_OUT*`b-1:0] quantization_register;
	wire quantization_out_finish;
	wire quantizer_ready;
    wire hand_shake;

	integer i;
	
	reg out_valid_sync;	
	always@(posedge clk or negedge rst_n) begin
		if(!rst_n) begin
			out_valid_sync <= 1'd0;
		end
		else begin
            out_valid_sync <= out_valid;
		end
	end

	always@(posedge clk or negedge rst_n) begin
		if(!rst_n) begin
			quantization_out <= 1'b0;
		end
		else begin 
			if(quantization_out_finish) begin
				quantization_out <= 1'b0;
			end
			else if(hand_shake) begin
				quantization_out <= 1'b1;
			end
			else begin
				quantization_out <= quantization_out;
			end
		end
	end

	assign quantizer_ready = ~quantization_out;

	assign hand_shake = quantizer_ready && out_valid_sync;

    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            hand_shake_d1 <= 1'd0;
        end
        else begin
            hand_shake_d1 <= hand_shake;
        end
    end

	reg [9:0] Quantization_out_Counter;
	always@(posedge clk or negedge rst_n) begin
		if(!rst_n) begin
		    Quantization_out_Counter <= 10'd0;
		end
		else begin
		    if(Quantization_out_Counter == 10'd1023) begin
		        Quantization_out_Counter <= `EDD_LAYER'd0;
		    end
		    else if(quantization_out) begin
		        Quantization_out_Counter <= Quantization_out_Counter+1'd1;
		    end
		    else begin
		        Quantization_out_Counter <= Quantization_out_Counter;
		    end
		end
	end
	assign quantization_out_finish = (Quantization_out_Counter == 10'd1023);


	always@(posedge clk or negedge rst_n) begin
		if(!rst_n) begin
			for(i=0; i<`b*`p; i=i+1) begin
				quantization_register[`PE_OUT*i+:`PE_OUT] <= `PE_OUT'd0;
			end
		end
		else if(hand_shake) begin
			for(i=0; i<`b*`p; i=i+1) begin
				quantization_register[`PE_OUT*i+:`PE_OUT] <= output_from_DAA[`PE_OUT*i+:`PE_OUT];
			end
		end
		else if(quantization_out)begin
			for(i=0; i<`b*`p-1; i=i+1) begin
				quantization_register[`PE_OUT*i+:`PE_OUT] <= quantization_register[`PE_OUT*(i+1)+:`PE_OUT];
			end
				quantization_register[`PE_OUT*(`b*`p-1)+:`PE_OUT] <= `PE_OUT'd0;
		end
		else begin
			for(i=0; i<`b*`p; i=i+1) begin
				quantization_register[`PE_OUT*i+:`PE_OUT] <= quantization_register[`PE_OUT*i+:`PE_OUT];
			end
		end
	end

	always@(posedge clk or negedge rst_n) begin
		if(!rst_n) begin
			Q_out <= `PE_OUT'd0;
		end
		else if(quantization_out) begin
			Q_out <= quantization_register[`PE_OUT*0+:`PE_OUT];
		end
		else begin
			Q_out <= `PE_OUT'd0;
		end
	end

endmodule
