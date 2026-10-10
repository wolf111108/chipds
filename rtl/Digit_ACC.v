module Digit_ACC(
    input clk,
    input rst_n,

    input [`d-1:0] input_digit,
    input signbit,
    input last_digit,
    input MS_Dw,
    
    input compute_en,
    input quantizer_hand_shake,
    
    input signed [`WEIGHT_D-1:0] weight,
    output reg signed [`PE_OUT-1:0] acc_out
);


    reg signed [6:0] out;
    
    wire ifadd1;
    assign ifadd1 = last_digit&signbit;
    
    wire [2:0] input_digit_add1;
    assign input_digit_add1[0] = (ifadd1)? input_digit[0] ^ 1'b1 : input_digit[0];
    wire input_digit_add1_c0;
    assign input_digit_add1_c0 = input_digit[0] & 1'b1;
    
    assign input_digit_add1[1] = (ifadd1)? input_digit[1] ^ input_digit_add1_c0 : input_digit[1];
    wire input_digit_add1_c1;
    assign input_digit_add1_c1 = input_digit[1] & input_digit_add1_c0;
    
    assign input_digit_add1[2] = (ifadd1)? input_digit_add1_c1 : 1'b0;
    
    wire signed [6:0] result;
//    reg signed [6:0] result_with_sign;
    
    wire [2:0] pp0;
    wire [2:0] pp1;
    wire [2:0] pp2;
    wire [2:0] pp3; 
    
    reg [2:0] signed_pp3;
    wire [2:0] twos_com_pp3;
        
    assign pp0[0] = weight[0] & input_digit_add1[0];
    assign pp0[1] = weight[0] & input_digit_add1[1];
    assign pp1[0] = weight[1] & input_digit_add1[0];
    assign pp1[1] = weight[1] & input_digit_add1[1];
    assign pp2[0] = weight[2] & input_digit_add1[0];
    assign pp2[1] = weight[2] & input_digit_add1[1];
    assign pp3[0] = weight[3] & input_digit_add1[0];
    assign pp3[1] = weight[3] & input_digit_add1[1];
    
    // extended
    assign pp0[2] = weight[0] & input_digit_add1[2];
    assign pp1[2] = weight[1] & input_digit_add1[2];
    assign pp2[2] = weight[2] & input_digit_add1[2];
    assign pp3[2] = weight[3] & input_digit_add1[2];

    assign result[0] = pp0[0];
    
    always@(*) begin
        if((MS_Dw & weight[3]) == 1'b1) begin
            signed_pp3[0] = ~pp3[0];
            signed_pp3[1] = ~pp3[1];
            signed_pp3[2] = ~pp3[2];
        end
        else begin
            signed_pp3[0] = pp3[0];
            signed_pp3[1] = pp3[1];
            signed_pp3[2] = pp3[2];
        end
    end
    
    wire signed_pp3_c0;
    DAA_ha DAA_pp3_ha0(
           .a(signed_pp3[0]),
           .cin(weight[3]),
           .sum(twos_com_pp3[0]),
           .co(signed_pp3_c0)
        );
        
    wire signed_pp3_c1;
    DAA_ha DAA_pp3_ha1(
       .a(signed_pp3[1]),
       .cin(signed_pp3_c0),
       .sum(twos_com_pp3[1]),
       .co(signed_pp3_c1)
    );
    
    assign twos_com_pp3[2] = signed_pp3[2] ^ signed_pp3_c1;

    wire res_c1;
    DAA_ha DAA_res1(
       .a(pp0[1]),
       .cin(pp1[0]),
       .sum(result[1]),
       .co(res_c1)
    );
    
    // res2 full adder  
    wire res_c2;
    assign result[2] = pp1[1] ^ pp2[0] ^ res_c1 ^ pp0[2];
    assign res_c2 = (pp1[1]&pp2[0]) | (pp2[0]&res_c1) | (pp1[1]&res_c1);

    // res3 full adder  
    wire res_c3_MS_Dw;
    assign result[3] = (MS_Dw)? pp2[1] ^ twos_com_pp3[0] ^ res_c2 ^ pp1[2]: pp2[1] ^ pp3[0] ^ res_c2 ^ pp1[2];
    assign res_c3_MS_Dw = (pp2[1]&twos_com_pp3[0]) | (twos_com_pp3[0]&res_c2) | (pp2[1]&res_c2);

    wire res_c3;
    assign res_c3 = (pp2[1]&pp3[0]) | (pp3[0]&res_c2) | (pp2[1]&res_c2);
    //res4 half adder
    wire res_c4;
    assign result[4] = (MS_Dw)? twos_com_pp3[1] ^ res_c3_MS_Dw ^ pp2[2]: pp3[1] ^ res_c3 ^ pp2[2];
    assign res_c4 = pp3[1] & res_c3;
    
    assign result[5] = (MS_Dw)? twos_com_pp3[2] : res_c4 ^ pp3[2];
    assign result[6] = (MS_Dw)? result[5]:1'b0;
    
    always@(posedge clk or negedge rst_n) begin
		if(!rst_n) begin
			out <= 7'd0;
		end
		else begin		
		    if(signbit) begin
		        out <= -result;
		    end
		    else begin
		        out <= result;
		    end
		end
    end
    
    
    always@(posedge clk or negedge rst_n) begin: accumulation_reg
        if(!rst_n) begin
            acc_out <= `PE_OUT'd0;
        end
        else begin
            if (quantizer_hand_shake) begin
               acc_out <= `PE_OUT'd0;
            end
            else if(compute_en) begin
               acc_out <= acc_out + out; 
            end
            else begin
               acc_out <= acc_out;
            end
        end
    end
endmodule
