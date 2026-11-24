// Verify independent resident slot selection, including the high bits,
// two detection windows and reuse across compute commands.
`timescale 1ns/1ps
module tb_resident_slots;
    reg clk=0, rst=1, write_rows=0, start=0;
    always #2.5 clk=~clk;
    reg [2:0] a_slot;
    reg [4:0] w_slot, addr;
    reg [7:0] pair_sel;
    reg [15:0] a_data, w_data;
    wire valid, done;
    wire [5:0] digits;
    wire [15:0] weight;
    mm_tile_frontend #(.P(2),.C(4),.K_MAX(17),.RESIDENT_TILES(1)) dut (
        .clk(clk),.rst(rst),.act_we(write_rows),.act_bank(a_slot),.act_addr(addr),
        .act_data(a_data),.weight_we(write_rows),.weight_bank(w_slot),.weight_addr(addr),
        .weight_data(w_data),.start(start),.run_bank(pair_sel),.k_last(5'd16),
        .digit_plane(2'd0),.skip_enable(1'b1),.issue_valid(valid),.issue_digit(digits),
        .issue_sign(),.issue_plane(),.issue_weight(weight),.frontend_done(done)
    );
    function automatic [15:0] w_value(input integer slot, row_id);
        w_value = slot*32 + row_id;
    endfunction
    task automatic check_pair(input reg [2:0] a, input reg [4:0] w);
        integer seen, row_id;
        begin
            pair_sel={w,a}; start=1;
            @(negedge clk); start=0; pair_sel=~pair_sel;
            seen=0;
            while (1) begin
                if (valid) begin
                    row_id=(seen==0) ? int'(a) : 16;
                    if (digits!==6'b001001 || weight!==w_value(w,row_id)) $fatal(1,"wrong slot/row");
                    seen++;
                end
                if (done) begin
                    if (seen!=2) $fatal(1,"expected two retained K groups");
                    disable check_pair;
                end
                @(negedge clk);
            end
        end
    endtask
    initial begin
        repeat(3) @(negedge clk);
        rst=0;
        for (integer s=0;s<32;s++) begin
            for (integer k=0;k<17;k++) begin
                a_slot=s%8; w_slot=s; addr=k;
                a_data=(k==s%8 || k==16) ? 16'h0101 : 0;
                w_data=w_value(s,k); write_rows=1;
                @(negedge clk);
            end
        end
        write_rows=0;
        for (integer s=0;s<32;s++) check_pair((s+3)%8,s);
        check_pair(7,31); check_pair(0,31);
        $display("PASS resident operand slot selection"); $finish;
    end
    initial begin #100000; $fatal(1,"timeout"); end
endmodule
