`timescale 1ns/1ps
`default_nettype none

module tb_packing #(
    parameter bit HARD = 0
);
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1, ce = 1, in_valid = 0;
    reg [8:0] d = '0;
    reg [15:0] w = '0;
    reg [2:0] token_sign = '0;
    reg [3:0] expected_valid = '0;
    reg [65:0] expected [0:3];
    integer checked = 0;

    // Independent scalar reference. Only the oracle uses generic multiplication.
    function automatic [65:0] reference_products;
        integer row, col;
        integer signed magnitude, weight, product;
        begin
            for (row = 0; row < 3; row = row + 1) begin
                magnitude = int'(d[row*3 +: 3]);
                for (col = 0; col < 2; col = col + 1) begin
                    weight = int'($signed(w[col*8 +: 8]));
                    product = magnitude * weight;
                    if (token_sign[row]) product = -product;
                    reference_products[(row*2+col)*11 +: 11] = product[10:0];
                end
            end
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            expected_valid = '0;
            for (integer i = 0; i < 4; i = i + 1) expected[i] = '0;
        end else if (ce) begin
            for (integer i = 3; i > 0; i = i - 1) expected[i] = expected[i-1];
            expected[0] = reference_products();
            expected_valid = {expected_valid[2:0], in_valid};
            if (expected_valid[3]) checked = checked + 1;
        end
    end

    for (genvar i = 0; i < 10; i = i + 1) begin : g_case
        localparam integer ROWS = i == 0 ? 1 : (i <= 2 ? 2 : 3);
        localparam integer COLS = i == 0 ? 1 : 2;
        localparam integer MODE = i == 2 ? 1 : i == 4 ? 2 :
            (i == 5 || i == 8) ? 3 : (i == 6 || i == 9) ? 4 : i == 7 ? 5 : 0;
        localparam integer WIDTH = ROWS*COLS*11;
        wire valid;
        wire [WIDTH-1:0] products;
        dsp_packing_dse #(
            .ROWS(ROWS), .COLS(COLS), .MODE(MODE), .LAYOUT(i >= 8 ? 1 : 0), .HARD(HARD)
        ) u_dut (
            .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
            .d(d[ROWS*3-1:0]), .w(w[COLS*8-1:0]), .token_sign(token_sign[ROWS-1:0]),
            .out_valid(valid), .products(products)
        );
        always @(posedge clk) begin
            #1;
            if (valid !== expected_valid[3])
                $fatal(1, "case %0d: out_valid mismatch at %t", i, $time);
            if (valid && products !== expected[3][WIDTH-1:0])
                $fatal(1, "case %0d: got %h expected %h at %t",
                    i, products, expected[3][WIDTH-1:0], $time);
        end
    end

    initial begin
        repeat (5) @(negedge clk);
        rst = 0;
        in_valid = 1;
        for (integer a = 0; a < 5; a = a + 1)
            for (integer b = 0; b < 5; b = b + 1)
                for (integer c = 0; c < 5; c = c + 1)
                    for (integer j = 0; j < 256; j = j + 1) begin
                        d = {c[2:0], b[2:0], a[2:0]};
                        w = {8'h80, j[7:0]};
                        token_sign = 3'b111;
                        @(negedge clk);
                        w = {j[7:0], 8'h80};
                        token_sign = 3'b010;
                        @(negedge clk);
                    end
        repeat (20000) begin
            rst = ($urandom_range(199,0) == 0);
            ce = ($urandom_range(4,0) != 0);
            in_valid = ($urandom_range(3,0) != 0);
            for (integer row = 0; row < 3; row = row + 1)
                d[row*3 +: 3] = 3'($urandom_range(4,0));
            w = 16'($urandom);
            token_sign = 3'($urandom);
            @(negedge clk);
        end
        rst = 0;
        ce = 1;
        in_valid = 0;
        repeat (5) @(negedge clk);
        $display("PASS: 10 DSE variants, %0d product bundles, HARD=%0d", checked, HARD);
        $finish;
    end
endmodule

`default_nettype wire
