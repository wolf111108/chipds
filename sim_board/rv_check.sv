`timescale 1ns/1ps
module rv_check #(parameter integer WIDTH=8)(
    input wire clk,rst,valid,ready,
    input wire [WIDTH-1:0] payload
);
    reg stalled=0;
    reg [WIDTH-1:0] held;
    always @(posedge clk) begin
        if(rst) stalled<=0;
        else begin
            if(stalled && (valid!==1'b1 || payload!==held)) $fatal(1,"RV_HOLD: %m changed a stalled transfer");
            if(valid && (^payload===1'bx)) $fatal(1,"RV_X: %m unknown active payload");
            stalled<=valid && !ready;
            held<=payload;
        end
    end
endmodule
