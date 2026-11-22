`timescale 1ns/1ps
`include "config_v2.vh"

// Exercise the W4 boundary directly so the first post-abort beat can arrive
// immediately, including when the local accumulator reset is still active.
module tb_w4_clear;
    localparam P = `V2_P, C = `V2_C;
    reg clk = 0, rst = 1, start = 0, start_next = 0, valid = 0;
    always #5 clk = ~clk;
    reg [`V2_CMD_W-1:0] ctx = 0;
    reg [`V2_MAC_BITS(4)-1:0] payload = 0;
    wire ready, retire, empty;
    wire [44:0] tag;
    wire [P*C*32-1:0] sums;
    dsp_mac_array_w4 #(.GROUP_ACC_CLEAR(1)) dut (
        .clk(clk), .rst(rst), .start(start), .start_next(start_next),
        .context_i(ctx), .mac_enable(1'b1), .mac_valid(valid), .mac_ready(ready),
        .mac_payload(payload), .mac_retire_valid(retire), .mac_retire_payload(tag),
        .pipe_empty(empty), .sum_tile(sums)
    );

    // Each accepted beat contributes +/- 4**plane; alternating signed weights
    // give opposite sums in adjacent columns, including the partial final tile.
    reg [3:0] live = 0;
    reg [44:0] tags [0:3];
    integer terms [0:3];
    integer expected = 0, seq = 0;
    task automatic tick(input bit reset_now, arm_start, start_now, offer,
                        input integer plane);
        begin
            @(negedge clk);
            rst = reset_now;
            start_next = arm_start;
            start = start_now;
            valid = offer;
            seq = seq + 1;
            payload[31:0] = seq;
            payload[34:32] = plane;
            #1;
            if (ready !== !(rst || start) || retire !== (live[3] && !rst && !start))
                $fatal(1, "ready/retire mismatch at step %0d", seq);
            if (retire && tag !== tags[3])
                $fatal(1, "retired tag mismatch at step %0d", seq);
            @(posedge clk);
            if (rst || start) begin
                live = 0;
                expected = 0;
            end else begin
                if (live[3]) expected = expected + terms[3];
                for (integer i=3; i>0; i=i-1) begin
                    tags[i] = tags[i-1];
                    terms[i] = terms[i-1];
                end
                tags[0] = payload[44:0];
                terms[0] = 1 << (2*plane);
                live = {live[2:0], valid};
            end
            #1;
            if (empty !== (live == 0))
                $fatal(1, "pipe_empty mismatch at step %0d", seq);
            // START clears on this edge. An unannounced reset clears the
            // physical sums by the next edge; retirement is masked immediately.
            if (!rst) begin
                for (integer i=0; i<P*C; i=i+1)
                    if ($signed(sums[32*i +: 32]) !== ((i%C)%2 ? -expected : expected))
                        $fatal(1, "sum mismatch at step %0d lane %0d", seq, i);
            end
        end
    endtask

    task automatic drain;
        repeat (5) tick(0,0,0,0,0);
    endtask

    initial begin
        ctx[91:88] = P;
        ctx[100:92] = C;
        for (integer r=0; r<P; r=r+1) payload[45+2*r +: 2] = 1;
        for (integer c=0; c<C; c=c+1) payload[45+3*P+4*c +: 4] = c%2 ? 4'hf : 4'h1;
        #120; // Allow UNISIM glbl.GSR to release when using vendor models.
        tick(1,0,0,1,3);
        tick(0,0,0,1,2);
        drain();
        // Nonzero prior job, a START with no subsequent issues (all skipped),
        // then another START and consecutive accepted beats.
        repeat (2) begin
            tick(0,1,0,0,0);
            tick(0,0,1,1,3);
            drain();
        end
        for (integer plane=0; plane<4; plane=plane+1) tick(0,0,0,1,plane);
        drain();
        // Abort in E1/E2/E3/E4, including coincidence with E5 writeback.
        for (integer depth=1; depth<=4; depth=depth+1) begin
            repeat (depth) tick(0,0,0,1,1);
            tick(1,0,0,1,3);
            tick(0,0,0,1,2);
            drain();
        end
        $display("W4_CLEAR_PASS P=%0d C=%0d DSP_ACC=%0d", P,C,`V2_W4_DSP_ACC);
        $finish;
    end
endmodule
