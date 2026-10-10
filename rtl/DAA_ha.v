`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2022/12/11 15:55:02
// Design Name: 
// Module Name: DAA_fa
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

module DAA_ha(a,cin,sum,co);
input a,cin;
output sum,co; 

assign sum = a ^ cin;
assign co = a & cin;

endmodule

