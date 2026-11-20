// Check both implementations against a modular 32-bit reference at every edge.
`timescale 1ns/1ps
module tb_acc_dsp;
    reg clk=0, rst=1, ce=0, valid=0;
    reg signed [6:0] product=0;
    reg [4:0] shift=0;
    wire [31:0] sums [0:1];
    wire [1:0] commit;
    always #2.5 clk = ~clk;
    for (genvar mode=0; mode<2; mode=mode+1) begin : g_dut
        bg_pe_accumulate #(.R(1), .C(1), .USE_DSP_ACC(mode)) dut (
            .clk(clk), .rst(rst), .ce(ce), .product_valid(valid),
            .products(product), .act_shift(shift), .commit_valid(commit[mode]), .sums(sums[mode])
        );
    end
    reg [31:0] expected=0;
    reg [4:0] shifts [0:3];
    task step(input bit clear, enable, fire, input integer value, amount);
        @(negedge clk);
        rst=clear; ce=enable; valid=fire; product=value; shift=amount;
        @(posedge clk);
        if (clear) begin
            expected=0;
            for (integer i=0; i<4; i=i+1) shifts[i]=0;
        end else if (enable) begin
            if (fire) expected=expected + (value <<< shifts[3]);
            for (integer i=3; i>0; i=i-1) shifts[i]=shifts[i-1];
            shifts[0]=amount;
        end
        #1;
        if (sums[0] !== expected || sums[1] !== expected ||
            commit !== {2{!clear && enable && fire}})
            $fatal(1,"expected %h fabric %h DSP %h commit %b",expected,sums[0],sums[1],commit);
    endtask
    initial begin
        #110; // Wait for UNISIM global set/reset.
        step(1,0,1,0,0);
        repeat (4) step(0,1,0,0,30);
        repeat (4) step(0,1,1,1,30); // Cross signed overflow and wrap to zero.
        step(0,1,1,-1,4);
        step(0,0,1,31,0); // Stall the shift pipeline and P register.
        step(1,0,1,1,0);  // Reset takes priority over the disabled clock enable.
        for (integer i=0; i<150; i=i+1)
            step(0, i%5!=0, i%7!=0, (i*17)%128-64, (i*11)%32);
        $display("ACC_DSP_PASS");
        $finish;
    end
endmodule
