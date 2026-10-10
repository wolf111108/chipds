module MUL_12b
#(
    parameter BIT_WIDTH = 12
)
(
    input clk,
    input [BIT_WIDTH-1:0]a,
    input [BIT_WIDTH-1:0]b,

    output reg [2*BIT_WIDTH-1:0]o
);

    always@(posedge clk) begin
        o <= a*b; 
    end
endmodule



