`timescale 1ns/1ps
`default_nettype none

// One fixed DUT instance per benchmark, checked against scalar multiplication.
module tb_packing;
    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1;
    reg ce = 1;
    reg in_valid = 0;
    reg [8:0] d = '0;
    reg [15:0] w = '0;
    reg [2:0] token_sign = '0;
    reg [3:0] expected_valid = '0;
    reg [65:0] expected [0:3];
    integer checked = 0;

    // Independent scalar reference. Only the oracle uses generic multiplication.
    function automatic [65:0] reference_products;
        integer row;
        integer col;
        integer signed magnitude;
        integer signed weight;
        integer signed product;
        begin
            for (row = 0; row < 3; row = row + 1) begin
                magnitude = int'(d[row*3 +: 3]);
                for (col = 0; col < 2; col = col + 1) begin
                    weight = int'($signed(w[col*8 +: 8]));
                    product = magnitude * weight;
                    if (token_sign[row]) begin
                        product = -product;
                    end
                    reference_products[(row*2+col)*11 +: 11] = product[10:0];
                end
            end
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            expected_valid = '0;
            for (integer i = 0; i < 4; i = i + 1) begin
                expected[i] = '0;
            end
        end else if (ce) begin
            for (integer i = 3; i > 0; i = i - 1) begin
                expected[i] = expected[i-1];
            end
            expected[0] = reference_products();
            expected_valid = {expected_valid[2:0], in_valid};
            if (expected_valid[3]) begin
                checked = checked + 1;
            end
        end
    end

    wire valid_soft_1x1;
    wire [10:0] products_soft_1x1;
    soft_1x1 u_soft_1x1 (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[2:0]),
        .w(w[7:0]),
        .token_sign(token_sign[0:0]),
        .out_valid(valid_soft_1x1),
        .products(products_soft_1x1)
    );

    wire valid_soft_2x2;
    wire [43:0] products_soft_2x2;
    soft_2x2 u_soft_2x2 (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[5:0]),
        .w(w[15:0]),
        .token_sign(token_sign[1:0]),
        .out_valid(valid_soft_2x2),
        .products(products_soft_2x2)
    );

    wire valid_pack_2x2;
    wire [43:0] products_pack_2x2;
    pack_2x2 u_pack_2x2 (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[5:0]),
        .w(w[15:0]),
        .token_sign(token_sign[1:0]),
        .out_valid(valid_pack_2x2),
        .products(products_pack_2x2)
    );

    wire valid_soft_3x2;
    wire [65:0] products_soft_3x2;
    soft_3x2 u_soft_3x2 (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[8:0]),
        .w(w[15:0]),
        .token_sign(token_sign[2:0]),
        .out_valid(valid_soft_3x2),
        .products(products_soft_3x2)
    );

    wire valid_hybrid_3x2;
    wire [65:0] products_hybrid_3x2;
    hybrid_3x2 u_hybrid_3x2 (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[8:0]),
        .w(w[15:0]),
        .token_sign(token_sign[2:0]),
        .out_valid(valid_hybrid_3x2),
        .products(products_hybrid_3x2)
    );

    wire valid_overpack_a_fabric;
    wire [65:0] products_overpack_a_fabric;
    overpack_a_fabric u_overpack_a_fabric (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[8:0]),
        .w(w[15:0]),
        .token_sign(token_sign[2:0]),
        .out_valid(valid_overpack_a_fabric),
        .products(products_overpack_a_fabric)
    );

    wire valid_overpack_a_dsp_add;
    wire [65:0] products_overpack_a_dsp_add;
    overpack_a_dsp_add u_overpack_a_dsp_add (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[8:0]),
        .w(w[15:0]),
        .token_sign(token_sign[2:0]),
        .out_valid(valid_overpack_a_dsp_add),
        .products(products_overpack_a_dsp_add)
    );

    wire valid_overpack_a_dsp_sub;
    wire [65:0] products_overpack_a_dsp_sub;
    overpack_a_dsp_sub u_overpack_a_dsp_sub (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[8:0]),
        .w(w[15:0]),
        .token_sign(token_sign[2:0]),
        .out_valid(valid_overpack_a_dsp_sub),
        .products(products_overpack_a_dsp_sub)
    );

    wire valid_overpack_b_fabric;
    wire [65:0] products_overpack_b_fabric;
    overpack_b_fabric u_overpack_b_fabric (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[8:0]),
        .w(w[15:0]),
        .token_sign(token_sign[2:0]),
        .out_valid(valid_overpack_b_fabric),
        .products(products_overpack_b_fabric)
    );

    wire valid_overpack_b_dsp_add;
    wire [65:0] products_overpack_b_dsp_add;
    overpack_b_dsp_add u_overpack_b_dsp_add (
        .clk(clk),
        .rst(rst),
        .ce(ce),
        .in_valid(in_valid),
        .d(d[8:0]),
        .w(w[15:0]),
        .token_sign(token_sign[2:0]),
        .out_valid(valid_overpack_b_dsp_add),
        .products(products_overpack_b_dsp_add)
    );

    task automatic check_result(
        input string case_name,
        input actual_valid,
        input [65:0] actual_products,
        input [65:0] expected_products
    );
        begin
            if (actual_valid !== expected_valid[3]) begin
                $fatal(1, "%s: out_valid mismatch at %t", case_name, $time);
            end
            if (actual_valid && actual_products !== expected_products) begin
                $fatal(1, "%s: got %h expected %h at %t",
                       case_name, actual_products, expected_products, $time);
            end
        end
    endtask

    always @(posedge clk) begin
        #1;
        check_result("soft_1x1", valid_soft_1x1,
                     {55'd0, products_soft_1x1}, {55'd0, expected[3][10:0]});
        check_result("soft_2x2", valid_soft_2x2,
                     {22'd0, products_soft_2x2}, {22'd0, expected[3][43:0]});
        check_result("pack_2x2", valid_pack_2x2,
                     {22'd0, products_pack_2x2}, {22'd0, expected[3][43:0]});
        check_result("soft_3x2", valid_soft_3x2,
                     products_soft_3x2, expected[3]);
        check_result("hybrid_3x2", valid_hybrid_3x2,
                     products_hybrid_3x2, expected[3]);
        check_result("overpack_a_fabric", valid_overpack_a_fabric,
                     products_overpack_a_fabric, expected[3]);
        check_result("overpack_a_dsp_add", valid_overpack_a_dsp_add,
                     products_overpack_a_dsp_add, expected[3]);
        check_result("overpack_a_dsp_sub", valid_overpack_a_dsp_sub,
                     products_overpack_a_dsp_sub, expected[3]);
        check_result("overpack_b_fabric", valid_overpack_b_fabric,
                     products_overpack_b_fabric, expected[3]);
        check_result("overpack_b_dsp_add", valid_overpack_b_dsp_add,
                     products_overpack_b_dsp_add, expected[3]);
    end

    initial begin
        repeat (5) @(negedge clk);
        rst = 0;
        in_valid = 1;
        for (integer a = 0; a < 5; a = a + 1) begin
            for (integer b = 0; b < 5; b = b + 1) begin
                for (integer c = 0; c < 5; c = c + 1) begin
                    for (integer j = 0; j < 256; j = j + 1) begin
                        d = {c[2:0], b[2:0], a[2:0]};
                        w = {8'h80, j[7:0]};
                        token_sign = 3'b111;
                        @(negedge clk);
                        w = {j[7:0], 8'h80};
                        token_sign = 3'b010;
                        @(negedge clk);
                    end
                end
            end
        end
        repeat (20000) begin
            rst = ($urandom_range(199,0) == 0);
            ce = ($urandom_range(4,0) != 0);
            in_valid = ($urandom_range(3,0) != 0);
            for (integer row = 0; row < 3; row = row + 1) begin
                d[row*3 +: 3] = 3'($urandom_range(4,0));
            end
            w = 16'($urandom);
            token_sign = 3'($urandom);
            @(negedge clk);
        end
        rst = 0;
        ce = 1;
        in_valid = 0;
        repeat (5) @(negedge clk);
        $display("PASS: 10 fixed DSE variants, %0d product bundles", checked);
        $finish;
    end
endmodule

`default_nettype wire
