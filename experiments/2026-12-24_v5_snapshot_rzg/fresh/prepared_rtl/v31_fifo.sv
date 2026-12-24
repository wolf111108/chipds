// Synchronous BRAM FIFO with a registered head. Occupancy includes the head.
module v31_fifo (
    input wire clk, rst, push, pop,
    input wire [511:0] din,
    output reg [511:0] dout,
    output reg valid,
    output wire [8:0] level
);
    (* ram_style="block" *) reg [511:0] mem[0:255];
    reg [7:0] wr, rd;
    reg [8:0] stored;
    wire fetch = (!valid || pop) && stored != 0;
    assign level = stored + valid;
    always @(posedge clk) begin
        if (push) mem[wr] <= din;
        if (fetch) dout <= mem[rd];
        if (rst) begin
            wr <= 0;
            rd <= 0;
            stored <= 0;
            valid <= 0;
        end else begin
            if (push) wr <= wr + 1'b1;
            if (fetch) rd <= rd + 1'b1;
            stored <= stored + push - fetch;
            if (!valid || pop) valid <= fetch;
        end
    end
endmodule
