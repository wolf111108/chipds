`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/11/12 12:10:58
// Design Name: 
// Module Name: EAD_mux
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

module ED_mux(
    input clk,
    input rst_n,
    input poping0,
    input poping1,
    input first_load,
    input [`d-1:0] ITSB0_ED_output,
    input ITSB0_sign,
    input [`d-1:0] ITSB1_ED_output,
    input ITSB1_sign,
    input ITSB_output_select,
	input EDN1_Exception,
    input Wait1_Exception,
    output reg [16*`d-1:0] ED_output,
    output reg [16-1:0] sign_output
    );
    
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

    reg [`d-1:0] unsigned_ITSB0_ED_output;
    reg [`d-1:0] unsigned_ITSB1_ED_output;
    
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
        if(ITSB0_sign) begin
            unsigned_ITSB0_ED_output = ~ITSB0_ED_output;
        end
        else begin
            unsigned_ITSB0_ED_output = ITSB0_ED_output;
        end
    end
    
    always@(*) begin
        if(ITSB1_sign) begin
            unsigned_ITSB1_ED_output = ~ITSB1_ED_output;
        end
        else begin
            unsigned_ITSB1_ED_output = ITSB1_ED_output;
        end
    end

    reg [`d-1:0] ED_output_c0_reg1;
    reg sign_output_c0_reg1;

    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            ED_output_c0_reg1 <= `d'd0;
            sign_output_c0_reg1 <= 1'd0;
        end
        else begin
            if(poping0) begin
                ED_output_c0_reg1 <= unsigned_ITSB0_ED_output;
                sign_output_c0_reg1 <= ITSB0_sign;
            end
            else begin
                ED_output_c0_reg1 <= ED_output_c0_reg1;
                sign_output_c0_reg1 <= sign_output_c0_reg1;
            end
        end
    end
    

    reg [`d-1:0] ED_output_c1_reg1;
    reg sign_output_c1_reg1;

    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            ED_output_c1_reg1 <= `d'd0;
            sign_output_c1_reg1 <= 1'd0;
        end
        else begin
            if(poping1) begin
                ED_output_c1_reg1 <= unsigned_ITSB1_ED_output;
                sign_output_c1_reg1 <= ITSB1_sign;
            end
            else begin
                ED_output_c1_reg1 <= ED_output_c1_reg1;
                sign_output_c1_reg1 <= sign_output_c1_reg1;
            end
        end
    end


    reg [`d-1:0] ED_output_next;
    reg sign_output_next;

    always@(*) begin
        if(ITSB_output_select) begin
            if(Wait1_Exception_d1) begin
                ED_output_next = ED_output_c1_reg1;
                sign_output_next = sign_output_c1_reg1;
            end
            else if(poping1_d1) begin
                ED_output_next = unsigned_ITSB1_ED_output;
                sign_output_next = ITSB1_sign;
            end
            else begin
				if(first_load && EDN1_Exception) begin
                    ED_output_next = unsigned_ITSB1_ED_output;
                    sign_output_next = ITSB1_sign;
				end
                else if(first_load) begin
                    ED_output_next = ED_output_c1_reg1;
                    sign_output_next = sign_output_c1_reg1;
                end
                else begin
                    ED_output_next = unsigned_ITSB1_ED_output;
                    sign_output_next = ITSB1_sign;
                end
            end
        end
        else begin
            if(Wait1_Exception_d1) begin
                ED_output_next = ED_output_c0_reg1;
                sign_output_next = sign_output_c0_reg1;
            end
            else if(poping0_d1) begin
                ED_output_next = unsigned_ITSB0_ED_output;
                sign_output_next = ITSB0_sign;
            end
            else begin
				if(first_load && EDN1_Exception) begin
                    ED_output_next = unsigned_ITSB0_ED_output;
                    sign_output_next = ITSB0_sign;
				end
                else if(first_load) begin
                    ED_output_next = ED_output_c0_reg1;
                    sign_output_next = sign_output_c0_reg1;
                end
                else begin
                    ED_output_next = unsigned_ITSB0_ED_output;
                    sign_output_next = ITSB0_sign;
                end
            end
        end
    end

    // duplication
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            ED_output <= {`d*16{1'd0}}; 
            sign_output <= 16'd0;
        end
        else begin
            ED_output[`d*0 +: `d] <= ED_output_next;
            sign_output[0] <= sign_output_next;
            ED_output[`d*1 +: `d] <= ED_output_next;
            sign_output[1] <= sign_output_next;
            ED_output[`d*2 +: `d] <= ED_output_next;
            sign_output[2] <= sign_output_next;
            ED_output[`d*3 +: `d] <= ED_output_next;
            sign_output[3] <= sign_output_next;
            ED_output[`d*4 +: `d] <= ED_output_next;
            sign_output[4] <= sign_output_next;
            ED_output[`d*5 +: `d] <= ED_output_next;
            sign_output[5] <= sign_output_next;
            ED_output[`d*6 +: `d] <= ED_output_next;
            sign_output[6] <= sign_output_next;
            ED_output[`d*7 +: `d] <= ED_output_next;
            sign_output[7] <= sign_output_next;
            ED_output[`d*8 +: `d] <= ED_output_next;
            sign_output[8] <= sign_output_next;
            ED_output[`d*9 +: `d] <= ED_output_next;
            sign_output[9] <= sign_output_next;
            ED_output[`d*10 +: `d] <= ED_output_next;
            sign_output[10] <= sign_output_next;
            ED_output[`d*11 +: `d] <= ED_output_next;
            sign_output[11] <= sign_output_next;
            ED_output[`d*12 +: `d] <= ED_output_next;
            sign_output[12] <= sign_output_next;
            ED_output[`d*13 +: `d] <= ED_output_next;
            sign_output[13] <= sign_output_next;
            ED_output[`d*14 +: `d] <= ED_output_next;
            sign_output[14] <= sign_output_next;
            ED_output[`d*15 +: `d] <= ED_output_next;
            sign_output[15] <= sign_output_next;
        end
    end

    
endmodule
