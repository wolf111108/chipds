`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/10/31 20:42:58
// Design Name: 
// Module Name: DAA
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

module DAA(
    input clk,
    input rst_n,
    input compute_en,
    
    input [`p-1:0] signbit,
    input last_digit,
    input quantizer_hand_shake,
    input MS_Dw,
    input [`d-1:0] input_digit_p0,
    input [`d-1:0] input_digit_p1,
    input [`d-1:0] input_digit_p2,
    input [`d-1:0] input_digit_p3,
    input [`d-1:0] input_digit_p4,
    input [`d-1:0] input_digit_p5,
    input [`d-1:0] input_digit_p6,
    input [`d-1:0] input_digit_p7,

    input [`WEIGHT_D*`PE_BANK-1:0] weight_row,
    
    output [`p*`PE_OUT*`PE_BANK-1:0] output_row
    );
    
    reg last_digit_d1;
    always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            last_digit_d1 <= 1'd0;
        end
        else begin
            last_digit_d1 <= last_digit;
        end
    end

	reg MS_Dw_d1;
	 always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            MS_Dw_d1 <= 1'd0;
        end
        else begin
            MS_Dw_d1 <= MS_Dw;
        end
    end

	reg compute_en_d1;
	always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            compute_en_d1 <= 1'd0;
        end
        else begin
            compute_en_d1 <= compute_en;
        end
	end

	reg quantizer_hand_shake_d1;
	always@(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            quantizer_hand_shake_d1 <= 1'd0;
        end
        else begin
            quantizer_hand_shake_d1 <= quantizer_hand_shake;
        end
	end

    genvar i;
    // p0 bank0 digitacc row
    generate 
        for(i=0; i<`PE_BANK; i=i+1) begin: p0b0_digitacc_gen
            Digit_ACC Digit_ACC_p0b0(
                .clk(clk),
                .rst_n(rst_n),
                
                .input_digit(input_digit_p0),
                .signbit(signbit[0]),
                .last_digit(last_digit_d1),
                .MS_Dw(MS_Dw_d1),
                .compute_en(compute_en_d1),
                .quantizer_hand_shake(quantizer_hand_shake_d1),
                .weight(weight_row[`WEIGHT_D*i+:`WEIGHT_D]),
                .acc_out(output_row[`PE_BANK*0*`PE_OUT +`PE_OUT*i +:`PE_OUT])
            );
        end
    endgenerate


    // p1 digitacc row
    generate 
        for(i=0; i<`PE_BANK; i=i+1) begin: p1_digitacc_gen
            Digit_ACC Digit_ACC_p1(
                .clk(clk),
                .rst_n(rst_n),
                
                .input_digit(input_digit_p1),
                .signbit(signbit[1]),
                .last_digit(last_digit_d1),
                .MS_Dw(MS_Dw_d1),
                .compute_en(compute_en_d1),
                .quantizer_hand_shake(quantizer_hand_shake_d1),
                .weight(weight_row[`WEIGHT_D*i+:`WEIGHT_D]),
                .acc_out(output_row[`PE_BANK*1*`PE_OUT+`PE_OUT*i+:`PE_OUT])
            );
        end
    endgenerate
    
    // p2 digitacc row
    generate 
        for(i=0; i<`PE_BANK; i=i+1) begin: p2_digitacc_gen
            Digit_ACC Digit_ACC_p2(
                .clk(clk),
                .rst_n(rst_n),
                
                .input_digit(input_digit_p2),
                .signbit(signbit[2]),
                .last_digit(last_digit_d1),
                .MS_Dw(MS_Dw_d1),
                .compute_en(compute_en_d1),
                .quantizer_hand_shake(quantizer_hand_shake_d1),
                .weight(weight_row[`WEIGHT_D*i+:`WEIGHT_D]),
                .acc_out(output_row[`PE_BANK*2*`PE_OUT+`PE_OUT*i+:`PE_OUT])
            );
        end
    endgenerate
    
    // p3 digitacc row
    generate 
        for(i=0; i<`PE_BANK; i=i+1) begin: p3_digitacc_gen
            Digit_ACC Digit_ACC_p3(
                .clk(clk),
                .rst_n(rst_n),
                
                .input_digit(input_digit_p3),
                .signbit(signbit[3]),
                .last_digit(last_digit_d1),
                .MS_Dw(MS_Dw_d1),
                .quantizer_hand_shake(quantizer_hand_shake_d1),
                .weight(weight_row[`WEIGHT_D*i+:`WEIGHT_D]),
                .compute_en(compute_en_d1),
                .acc_out(output_row[`PE_BANK*3*`PE_OUT+`PE_OUT*i+:`PE_OUT])
            );
        end
    endgenerate
    
    // p4 digitacc row
    generate 
        for(i=0; i<`PE_BANK; i=i+1) begin: p4_digitacc_gen
            Digit_ACC Digit_ACC_p4(
                .clk(clk),
                .rst_n(rst_n),
                
                .input_digit(input_digit_p4),
                .signbit(signbit[4]),
                .last_digit(last_digit_d1),
                .MS_Dw(MS_Dw_d1),
                .quantizer_hand_shake(quantizer_hand_shake_d1),
                .weight(weight_row[`WEIGHT_D*i+:`WEIGHT_D]),
                .compute_en(compute_en_d1),
                .acc_out(output_row[`PE_BANK*4*`PE_OUT+`PE_OUT*i+:`PE_OUT])
            );
        end
    endgenerate
    
    // p5 digitacc row
    generate 
        for(i=0; i<`PE_BANK; i=i+1) begin: p5_digitacc_gen
            Digit_ACC Digit_ACC_p5(
                .clk(clk),
                .rst_n(rst_n),
                
                .input_digit(input_digit_p5),
                .signbit(signbit[5]),
                .last_digit(last_digit_d1),
                .MS_Dw(MS_Dw_d1),
                .quantizer_hand_shake(quantizer_hand_shake_d1),
                .weight(weight_row[`WEIGHT_D*i+:`WEIGHT_D]),
                .compute_en(compute_en_d1),
                .acc_out(output_row[`PE_BANK*5*`PE_OUT+`PE_OUT*i+:`PE_OUT])
            );
        end
    endgenerate
    
    // p6 digitacc row
    generate 
        for(i=0; i<`PE_BANK; i=i+1) begin: p6_digitacc_gen
            Digit_ACC Digit_ACC_p6(
                .clk(clk),
                .rst_n(rst_n),
                
                .input_digit(input_digit_p6),
                .signbit(signbit[6]),
                .last_digit(last_digit_d1),
                .MS_Dw(MS_Dw_d1),
                .quantizer_hand_shake(quantizer_hand_shake_d1),
                .weight(weight_row[`WEIGHT_D*i+:`WEIGHT_D]),
                .compute_en(compute_en_d1),
                .acc_out(output_row[`PE_BANK*6*`PE_OUT+`PE_OUT*i+:`PE_OUT])
            );
        end
    endgenerate
    
    // p7 digitacc row
    generate 
        for(i=0; i<`PE_BANK; i=i+1) begin: p7_digitacc_gen
            Digit_ACC Digit_ACC_p7(
                .clk(clk),
                .rst_n(rst_n),
                
                .input_digit(input_digit_p7),
                .signbit(signbit[7]),
                .last_digit(last_digit_d1),
                .MS_Dw(MS_Dw_d1),
                .quantizer_hand_shake(quantizer_hand_shake_d1),
                .weight(weight_row[`WEIGHT_D*i+:`WEIGHT_D]),
                .compute_en(compute_en_d1),
                .acc_out(output_row[`PE_BANK*7*`PE_OUT+`PE_OUT*i+:`PE_OUT])
            );
        end
    endgenerate
    
endmodule
