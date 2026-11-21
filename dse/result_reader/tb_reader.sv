`timescale 1ns/1ps
`include "config_v2.vh"
module tb_reader;
    localparam P = `V2_P, C = `V2_C, W = `V2_QIN_W;
    reg clk = 0, rst = 0, start = 0, emit_enable = 0, qin_ready = 0;
    reg [127:0] context_i = 0;
    reg [P*C*32-1:0] sum_tile;
    reg [C*64-1:0] qtable;
    wire [2:0] valid, empty;
    wire [W-1:0] payload [0:2];
    always #2.5 clk = !clk;

    result_reader mux (.qin_valid(valid[0]), .qin_payload(payload[0]), .reader_empty(empty[0]), .*);
    for (genvar d=1; d<3; d=d+1) begin : g_dut
        dse_reader #(.GROUPED(d==2)) dut
            (.qin_valid(valid[d]), .qin_payload(payload[d]), .reader_empty(empty[d]), .*);
    end

    integer seen[0:2], rows, cols, serial=0;
    integer first_edge[0:2], last_edge[0:2];
    reg [W-1:0] stalled_beat[0:2];
    reg [2:0] stalled;
    reg [31:0] rng = 32'h8591bcf1;
    function automatic [31:0] acc(input integer t, c);
        acc = (32'h9e3779b9*(1+t*C+c)) ^ (32'h94d049bb*serial);
    endfunction
    function automatic [63:0] param_for(input integer c);
        param_for = {25'h17cd8ef, 7'(c%63-31), 32'(32'hdea0beef*(c+serial))};
    endfunction
    function automatic [W-1:0] expected(input integer item);
        integer t,c;
        reg [63:0] qp;
        begin
            t = item / cols;
            c = item % cols;
            qp = param_for(c);
            expected = {(context_i[122:119]==4), qp[38:0], acc(t,c),
                        (item==rows*cols-1), (item==0),
                        32'(context_i[87:56]+c), 32'(context_i[55:24]+t),
                        context_i[23:8]};
        end
    endfunction
    // Entry/exit at a falling edge. Compare the transaction sampled at
    // the intervening rising edge before the DUT's nonblocking updates.
    task automatic tick(input integer edge_num);
        @(posedge clk);
        for (integer d=0; d<3; d=d+1) begin
            if (rst || start || !emit_enable) begin
                if (valid[d] !== 0) $fatal(1,"unexpected valid dut=%0d",d);
            end
            if (!rst && !start) begin
                if (stalled[d] && (payload[d] !== stalled_beat[d] ||
                                     (emit_enable && !valid[d])))
                    $fatal(1,"stall violation dut=%0d",d);
                if (valid[d] && qin_ready) begin
                    if (seen[d]>=rows*cols || payload[d] !== expected(seen[d]))
                        $fatal(1,"dut=%0d tile=%0d beat=%0d",d,serial,seen[d]);
                    if (seen[d]==0) first_edge[d]=edge_num;
                    last_edge[d]=edge_num;
                    seen[d]=seen[d]+1;
                end
                if (emit_enable && empty[d] && seen[d]!=rows*cols)
                    $fatal(1,"early empty dut=%0d",d);
            end
            if (rst || start) stalled[d]=0;
            else if (emit_enable) begin
                stalled[d]=valid[d] && !qin_ready;
                stalled_beat[d]=payload[d];
            end
        end
        @(negedge clk);
    endtask

    task automatic begin_tile(input integer m,n);
        serial=serial+1;
        rows=m;
        cols=n;
        context_i=0;
        context_i[23:8]=serial;
        context_i[55:24]=32'h1000+serial;
        context_i[87:56]=32'hffff0000-serial;
        context_i[91:88]=m;
        context_i[100:92]=n;
        context_i[122:119]=(serial%2) ? 4 : 8;
        start=1;
        emit_enable=0;
        qin_ready=1;
        for (integer d=0; d<3; d=d+1) seen[d]=0;
        tick(-1);
        if (empty !== 0) $fatal(1,"empty after START");
        start=0;
        // Sums first become stable immediately before EMIT.
        for (integer t=0; t<P; t=t+1)
            for (integer c=0; c<C; c=c+1)
                sum_tile[(t*C+c)*32 +: 32]=acc(t,c);
        for (integer c=0; c<C; c=c+1) qtable[c*64 +: 64]=param_for(c);
        emit_enable=1;
    endtask

    task automatic run_tile(input integer m,n, bubbles);
        integer cycle;
        begin_tile(m,n);
        cycle=0;
        while (empty !== 3'b111 && cycle < 10*P*C+64) begin
            rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
            qin_ready=!bubbles || rng[2:0]>2;
            emit_enable=!bubbles || rng[6:5]!=0;
            tick(cycle);
            cycle=cycle+1;
        end
        if (empty !== 3'b111) $fatal(1,"timeout");
        for (integer d=0; d<3; d=d+1) begin
            if (seen[d]!=m*n) $fatal(1,"wrong count");
            if (!bubbles && (first_edge[d]!=(d==0?1:2) ||
                last_edge[d]-first_edge[d]+1!=m*n+(d==1?(m-1)*(C-n):0)))
                $fatal(1,"latency/throughput dut=%0d first=%0d last=%0d",
                       d,first_edge[d],last_edge[d]);
        end
        emit_enable=1;
        qin_ready=1;
        tick(cycle);
    endtask

    initial begin
        @(negedge clk);
        rst=1;
        tick(-1);
        rst=0;
        if (empty !== 3'b111) $fatal(1,"reset failed");
        run_tile(P,C,0);
        run_tile(P,C,1);
        run_tile(1,1,0);
        run_tile(P,C-1,0);
        run_tile(P,C>32 ? 33 : C/2,1);
        // Cancel filled/stalled stages with START, then with reset.
        begin_tile(P,C);
        qin_ready=0;
        repeat (4) tick(0);
        run_tile(2,1,1);
        begin_tile(P,C);
        qin_ready=0;
        repeat (4) tick(0);
        rst=1;
        tick(-1);
        rst=0;
        if (empty !== 3'b111) $fatal(1,"reset did not flush tile");
        run_tile(1,C,0);
        $display("PASS result_reader P=%0d C=%0d all three variants",P,C);
        $finish;
    end
endmodule
