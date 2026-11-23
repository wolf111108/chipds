// Page/group select and payload alignment in a full-size VC709 BRAM stripe.
`timescale 1ns/1ps
`default_nettype none

module tb_v2_shared_stripe_ram;
    localparam integer DEPTH = 22944;
    localparam integer AW = $clog2(DEPTH);
    localparam integer N = 16;
    // Exercise equal local row indices in different pages/groups, including
    // both ends of the final partial page at [22528, 22943].
    localparam [16*N-1:0] ADDRESSES = {
        16'd0, 16'd2047, 16'd2048, 16'd2049, 16'd4095, 16'd4096,
        16'd8191, 16'd8192, 16'd8193, 16'd10240, 16'd16383, 16'd16384,
        16'd16385, 16'd22527, 16'd22528, 16'd22943
    };
    reg clk = 0;
    always #5 clk <= ~clk;
    reg wr_en = 0, rd_en = 0;
    reg [AW-1:0] wr_addr = 0, rd_addr = 0;
    reg [127:0] wr_data = 0;
    wire [127:0] rd_data;
    v2_shared_stripe_ram #(.DEPTH(DEPTH)) dut (.*);

    reg [127:0] model [0:N-1];
    reg [127:0] expected [0:3];
    reg [3:0] valid = 0;
    integer cycle = 0, checked = 0;
    task automatic step(input bit write, input integer wi, input bit read_en, input integer ri);
        integer t;
        reg [31:0] pattern;
        begin
            @(negedge clk);
            wr_en = write;
            rd_en = read_en;
            wr_addr = AW'(ADDRESSES[16*wi +: 16]);
            rd_addr = AW'(ADDRESSES[16*ri +: 16]);
            pattern = cycle * 32'h9e3779b9 + wi;
            wr_data = {pattern, ~pattern, {pattern[15:0],pattern[31:16]}, pattern ^ 32'ha5c312f4};
            if (write && read_en && wi == ri) $fatal(1,"fixture generated a collision");
            @(posedge clk);
            for (t=3; t>0; t=t-1) expected[t] = expected[t-1];
            valid = {valid[2:0],read_en};
            if (read_en) expected[0] = model[ri];
            if (write) model[wi] = wr_data;
            #1;
            if (valid[3]) begin
                if (rd_data !== expected[3])
                    $fatal(1,"stripe response at cycle %0d: %h expected %h",cycle,rd_data,expected[3]);
                checked = checked + 1;
            end
            cycle = cycle + 1;
        end
    endtask

    integer i;
    initial begin
        for (i=0; i<N; i=i+1) step(1,i,0,0);
        // The simultaneous write updates the word that the next cycle reads.
        // Five full passes eventually overwrite every word and change groups.
        for (i=0; i<5*N; i=i+1)
            step(1,((i+1)*7)%N,(i%6 != 2),(i*7)%N);
        for (i=0; i<N; i=i+1) step(0,0,1,i);
        repeat (3) step(0,0,0,0);
        $display("PASS shared stripe depth=%0d boundary_addresses=%0d checked_reads=%0d",DEPTH,N,checked);
        $finish;
    end
endmodule

`default_nettype wire
