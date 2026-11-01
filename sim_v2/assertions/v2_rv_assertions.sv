// Simulation-only checker shared by UVM and portable RTL tests.
// Samples BEFORE NBA, exactly like a receiver. Reset cancels a held item.
// Sequential implementation also works in simulators without concurrent SVA.
`timescale 1ns/1ps
module v2_rv_assertions #(
    parameter integer WIDTH = 1,
    parameter bit CHECK_RESET = 0
) (
    input wire clk,
    input wire rst,
    input wire valid,
    input wire ready,
    input wire [WIDTH-1:0] payload
);
    bit blocked = 0;
    logic [WIDTH-1:0] held;
    always @(posedge clk) begin
        if (rst) begin
            blocked <= 0;
            if (CHECK_RESET && valid !== 1'b0)
                $fatal(1, "%m: RV_RESET: producer valid during reset");
        end else begin
            // Case comparisons retain four-state checks and avoid Icarus 12's
            // false positive for $isunknown on a concatenated expression.
            if ((valid !== 1'b0 && valid !== 1'b1) ||
                (ready !== 1'b0 && ready !== 1'b1))
                $fatal(1, "%m: RV_CONTROL: X/Z on ready/valid");
            if (valid && $isunknown(payload))
                $fatal(1, "%m: RV_PAYLOAD: X/Z on valid payload");
            if (blocked && (valid !== 1'b1 || payload !== held))
                $fatal(1, "%m: RV_HOLD: producer changed blocked item");
            blocked <= valid && !ready;
            if (valid && !ready) held <= payload;
        end
    end
endmodule

