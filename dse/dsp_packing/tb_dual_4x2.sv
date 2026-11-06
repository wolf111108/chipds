`timescale 1ns/1ps
`default_nettype none

// Independent scalar oracle for both two-block 4x2 packing compositions.
// Checks every cycle, including invalid bubbles and ce=0 holds.
module tb_dual_4x2;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1, ce = 1, in_valid = 0;
    reg [23:0] d = '0;
    reg [15:0] w = '0;
    reg [7:0] token_sign = '0;
    reg [175:0] expected [0:3];
    reg [3:0] expected_valid = '0;
    integer checked = 0;
    integer cycles = 0;
    integer seed = 32'h42a6b802;
    integer random_discard;
    integer quotient;

    function automatic [175:0] reference_products;
        integer row, col;
        integer signed magnitude, weight, product_value;
        begin
            for (row=0; row<8; row=row+1) begin
                magnitude = int'(d[3*row +: 3]);
                for (col=0; col<2; col=col+1) begin
                    weight = int'($signed(w[8*col +: 8]));
                    product_value = magnitude * weight;
                    if (token_sign[row]) product_value = -product_value;
                    reference_products[(row*2+col)*11 +: 11] = product_value[10:0];
                end
            end
        end
    endfunction

    function automatic [7:0] edge_weight(input integer index);
        begin
            case (index % 9)
                0: edge_weight = 8'h80;
                1: edge_weight = 8'h81;
                2: edge_weight = 8'hbf;
                3: edge_weight = 8'hff;
                4: edge_weight = 8'h00;
                5: edge_weight = 8'h01;
                6: edge_weight = 8'h3f;
                7: edge_weight = 8'h7e;
                8: edge_weight = 8'h7f;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            expected_valid = '0;
            for (integer i=0; i<4; i=i+1) expected[i] = '0;
        end else if (ce) begin
            for (integer i=3; i>0; i=i-1) expected[i] = expected[i-1];
            expected[0] = reference_products();
            expected_valid = {expected_valid[2:0], in_valid};
            if (expected_valid[3]) checked = checked + 1;
        end
        cycles = cycles + 1;
    end

    wire valid_dual_4x2_add;
    wire [175:0] products_dual_4x2_add;
    dual_4x2_add u_dual_4x2_add (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d), .w(w), .token_sign(token_sign),
        .out_valid(valid_dual_4x2_add), .products(products_dual_4x2_add)
    );

    wire valid_dual_4x2_fabric;
    wire [175:0] products_dual_4x2_fabric;
    dual_4x2_fabric u_dual_4x2_fabric (
        .clk(clk), .rst(rst), .ce(ce), .in_valid(in_valid),
        .d(d), .w(w), .token_sign(token_sign),
        .out_valid(valid_dual_4x2_fabric), .products(products_dual_4x2_fabric)
    );

    task automatic check_result(
        input string name,
        input actual_valid,
        input [175:0] actual_products,
        input [175:0] expected_products
    );
        begin
            if (actual_valid !== expected_valid[3])
                $fatal(1, "%s valid mismatch at cycle %0d", name, cycles);
            if (actual_products !== expected_products)
                $fatal(1, "%s got %h expected %h cycle %0d rst=%b ce=%b", name,
                       actual_products, expected_products, cycles, rst, ce);
        end
    endtask

    always @(posedge clk) begin
        #1;
        check_result("dual_4x2_add", valid_dual_4x2_add, products_dual_4x2_add, expected[3]);
        check_result("dual_4x2_fabric", valid_dual_4x2_fabric, products_dual_4x2_fabric, expected[3]);
    end

    initial begin
        random_discard = $urandom(seed);
        // UNISIM glbl holds GSR for 100 ns; keep all pipelines reset beyond it.
        repeat (20) @(negedge clk);
        rst = 0;
        in_valid = 1;
        // Exhaust every signed INT8 weight pair; vary all row magnitudes/signs.
        for (integer pair=0; pair<65536; pair=pair+1) begin
            w = pair[15:0];
            for (integer row=0; row<8; row=row+1)
                d[3*row +: 3] = 3'((pair + row*17) % 5);
            token_sign = pair[7:0];
            @(negedge clk);
        end
        $display("Dual4x2: all 65536 weight pairs checked"); $fflush();
        // Exhaust all 5^8 legal BG vectors, interleaving signed edge weights.
        for (integer pattern=0; pattern<390625; pattern=pattern+1) begin
            quotient = pattern;
            for (integer row=0; row<8; row=row+1) begin
                d[3*row +: 3] = 3'(quotient % 5);
                quotient = quotient / 5;
            end
            w = {edge_weight(pattern/9), edge_weight(pattern)};
            token_sign = pattern[7:0];
            @(negedge clk);
        end
        $display("Dual4x2: all 390625 BG vectors checked"); $fflush();
        // Explicit +512, zero, all-ones residuals, stalls, and reset while stalled.
        d = {8{3'd4}};
        w = 16'h8080;
        token_sign = 8'hff;
        repeat (5) @(negedge clk);
        ce = 0;
        repeat (5) @(negedge clk);
        rst = 1;
        repeat (2) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);
        ce = 1;
        repeat (20000) begin
            rst = ($urandom_range(199,0) == 0);
            ce = ($urandom_range(4,0) != 0);
            in_valid = ($urandom_range(3,0) != 0);
            for (integer row=0; row<8; row=row+1)
                d[3*row +: 3] = 3'($urandom_range(4,0));
            w = 16'($urandom);
            token_sign = 8'($urandom);
            @(negedge clk);
        end
        rst = 0;
        ce = 1;
        in_valid = 0;
        repeat (5) @(negedge clk);
        $display("PASS: 2 dual_4x2 variants, %0d valid bundles, %0d cycles", checked, cycles);
        $finish;
    end
endmodule

`default_nettype wire
