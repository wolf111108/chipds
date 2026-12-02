// Exercise snapshot ownership across stalls and synchronous reset.
// iverilog -g2012 -s tb_snapshot_reset -DBG_PE_BEHAVIORAL -DV2_SOFT16_PLANE \
//   -DV2_ACC_SNAPSHOT -o /tmp/snapshot_reset -f v2/rtl/files.f v2/sim/soft16/tb_snapshot_reset.sv
// vvp /tmp/snapshot_reset
`timescale 1ns/1ps
module tb_snapshot_reset;
    reg clk = 0, rst = 1, compute = 0, drain = 0, out_ready = 0;
    reg write_en = 0;
    reg [4:0] write_addr = 0;
    wire cmd_ready, compute_done, drain_done, out_valid, out_last;
    always #2.5 clk = ~clk;

    v2_gemm_core #(.P(2), .C(30), .K_MAX(32), .ROW_DRAIN_LANES(5), .RESIDENT_TILES(0), .IA_WINDOW_WRITE(1)) dut (
        .clk(clk), .rst(rst), .compute(compute), .drain(drain), .out_ready(out_ready),
        .cmd_ready(cmd_ready), .compute_done(compute_done), .drain_done(drain_done),
        .out_valid(out_valid), .out_last(out_last),
        .act_we(write_en && write_addr[3:0] == 0), .act_bank(1'b0), .act_addr(write_addr),
        .act_data({32{8'd1}}), .weight_we(write_en), .weight_bank(1'b0),
        .weight_addr(write_addr), .weight_data({30{4'd1}}),
        .cfg_we(1'b0), .cfg_col(5'd0), .cfg_exp(7'sd0), .compute_bank(1'b0),
        .skip_enable(1'b0), .first_tile(1'b1), .digit_plane(2'd0), .weight_code(2'd0), .k_last(5'd20)
    );

    reg expected_active;
    always @(posedge clk) begin
        if (rst || (out_valid && out_last && out_ready))
            expected_active = 0;
        else if (cmd_ready && drain)
            expected_active = 1;
        #1;
        if (dut.drain_active !== expected_active)
            $fatal(1, "Snapshot ownership disagrees with accepted handshakes at %0t", $time);
    end

    task automatic start_plane;
        @(negedge clk); compute = 1;
        @(posedge clk); if (cmd_ready !== 1'b1) $fatal(1, "Compute rejected");
        @(negedge clk); compute = 0;
        wait (compute_done);
        @(negedge clk); drain = 1;
        @(posedge clk); if (cmd_ready !== 1'b1) $fatal(1, "Drain rejected");
        @(negedge clk); drain = 0;
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        for (integer k = 0; k <= 20; k++) begin
            write_addr = k;
            write_en = 1;
            @(negedge clk);
        end
        write_en = 0;
        start_plane();
        wait (out_valid);
        repeat (3) @(negedge clk);
        rst = 1; compute = 1; drain = 1;
        @(negedge clk);
        if ({dut.drain_active, cmd_ready, out_valid} !== 3'b000) $fatal(1, "Stalled reset");
        rst = 0; compute = 0; drain = 0;

        start_plane();
        out_ready = 1;
        wait (out_valid && out_last);
        @(negedge clk); out_ready = 0;
        repeat (4) @(negedge clk);
        if ({dut.drain_active, out_last} !== 2'b11) $fatal(1, "Lost stalled last beat");
        out_ready = 1;
        @(negedge clk);
        if ({dut.drain_active, drain_done} !== 2'b01) $fatal(1, "Last beat handshake");

        start_plane();
        wait (out_valid && out_last);
        @(negedge clk); rst = 1;
        @(negedge clk);
        if ({dut.drain_active, drain_done} !== 2'b00) $fatal(1, "Reset on last beat");
        rst = 0;
        start_plane();
        wait (drain_done);
        $display("PASS snapshot reset, stalled last beat and restart");
        $finish;
    end
    initial begin
        #20000;
        $fatal(1, "Snapshot reset test timed out");
    end
endmodule
