`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/11/01 09:30:28
// Design Name: 
// Module Name: ITSB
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


module ITSB(
    input clk,
    input rst_n,
    input ITSB_load,
    input poping,          // poping signal
    input freezing,
    input poping_finish,
    input [`d*`t-1:0] ITS_from_SRAM,
    input [`t-1:0] sign_input,
    input [`WEDA-1:0] EDA,
    
    output reg [`d-1:0] ED_to_DAA,
    output reg sign_output
    );
    
reg [`d*`t-1:0] ITS;
reg [`t-1:0] sign_reg;


// SRAM controller
// rED the ITS from the SRAM during the SQUEEZE phase
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        ITS <= `d*`t'd0;
    end
    else begin
        if(ITSB_load) begin
            ITS <= ITS_from_SRAM;
        end
        else begin
            ITS <= ITS;
        end
    end
end

// load signbit during the ITSB_load
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        sign_reg <= `t'd0;
    end
    else begin
        if(ITSB_load) begin
            sign_reg <= sign_input;
        end
        else begin
            sign_reg <= sign_reg;
        end
    end
end

// read ED out the effective digit according to EDA
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        ED_to_DAA <= `d'd0;
    end
    else begin
        if(poping_finish) begin
            ED_to_DAA <= `d'd0;
        end
        else if(freezing) begin
            ED_to_DAA <= ED_to_DAA;
        end
        else if(poping)
            case(EDA)
                `WEDA'd0: ED_to_DAA <= ITS[`d*0 +: `d];
                `WEDA'd1: ED_to_DAA <= ITS[`d*1 +: `d];
                `WEDA'd2: ED_to_DAA <= ITS[`d*2 +: `d];
                `WEDA'd3: ED_to_DAA <= ITS[`d*3 +: `d];
                `WEDA'd4: ED_to_DAA <= ITS[`d*4 +: `d];
                `WEDA'd5: ED_to_DAA <= ITS[`d*5 +: `d];
                `WEDA'd6: ED_to_DAA <= ITS[`d*6 +: `d];
                `WEDA'd7: ED_to_DAA <= ITS[`d*7 +: `d];
                `WEDA'd8: ED_to_DAA <= ITS[`d*8 +: `d];
                `WEDA'd9: ED_to_DAA <= ITS[`d*9 +: `d];
                `WEDA'd10: ED_to_DAA <= ITS[`d*10 +: `d];
                `WEDA'd11: ED_to_DAA <= ITS[`d*11 +: `d];
                `WEDA'd12: ED_to_DAA <= ITS[`d*12 +: `d];
                `WEDA'd13: ED_to_DAA <= ITS[`d*13 +: `d];
                `WEDA'd14: ED_to_DAA <= ITS[`d*14 +: `d];
                `WEDA'd15: ED_to_DAA <= ITS[`d*15 +: `d];
                // default: ED_to_DAA <= `d'd0;
            endcase
        else begin
            ED_to_DAA <= ED_to_DAA;
        end
    end
end

// read sign out
always@(posedge clk or negedge rst_n) begin
    if(!rst_n) begin
        sign_output <= 1'd0;
    end
    else begin
        if(poping_finish) begin
            sign_output <= 1'd0;
        end
        else if(freezing) begin
            sign_output <= sign_output;
        end
        else if(poping)
            case(EDA)
                `WEDA'd0: sign_output <= sign_reg[0];
                `WEDA'd1: sign_output <= sign_reg[1];
                `WEDA'd2: sign_output <= sign_reg[2];
                `WEDA'd3: sign_output <= sign_reg[3];
                `WEDA'd4: sign_output <= sign_reg[4];
                `WEDA'd5: sign_output <= sign_reg[5];
                `WEDA'd6: sign_output <= sign_reg[6];
                `WEDA'd7: sign_output <= sign_reg[7];
                `WEDA'd8: sign_output <= sign_reg[8];
                `WEDA'd9: sign_output <= sign_reg[9];
                `WEDA'd10: sign_output <= sign_reg[10];
                `WEDA'd11: sign_output <= sign_reg[11];
                `WEDA'd12: sign_output <= sign_reg[12];
                `WEDA'd13: sign_output <= sign_reg[13];
                `WEDA'd14: sign_output <= sign_reg[14];
                `WEDA'd15: sign_output <= sign_reg[15];
                // default: sign_output <= 1'd0;
            endcase
        else begin
            sign_output <= sign_output;
        end
    end
end
endmodule
