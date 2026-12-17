// Verify the whole no-VIO command path at the actual UART divider.
// The generated MIG interface is backed by the shared AXI model, not a PHY.
module tb_board;
    reg clk=0, sys_rst=1, uart_rxd=1;
    wire led_ready, led_busy, led_done, led_error;
    always #2.5 clk=~clk;
    v41_vc709 dut(.sys_clk_p(clk),.sys_clk_n(!clk),.sys_rst(sys_rst),
        .uart_rxd(uart_rxd),.led_ready(led_ready),.led_busy(led_busy),
        .led_done(led_done),.led_error(led_error),
        .ddr3_dq(),.ddr3_dqs_p(),.ddr3_dqs_n(),.ddr3_addr(),.ddr3_ba(),
        .ddr3_ras_n(),.ddr3_cas_n(),.ddr3_we_n(),.ddr3_reset_n(),
        .ddr3_ck_p(),.ddr3_ck_n(),.ddr3_cke(),.ddr3_cs_n(),.ddr3_odt(),.ddr3_dm());

    localparam [31:0] W='hfc0, A='h40fc0, Y='h80fc0;
    localparam [159:0] JOB={15'd0,1'b1,1'b0,11'd1018,8'd1,8'd1,5'd6,5'd1,10'd16,Y,A,W};
    task automatic send_byte(input [7:0] value);
        integer j;
        reg [9:0] bits;
        bits={1'b1,value,1'b0};
        for (j=0;j<10;j=j+1) begin
            uart_rxd=bits[j];
            repeat (200) @(negedge clk);
        end
    endtask
    task automatic submit(input bit corrupt);
        integer j;
        reg [7:0] checksum;
        checksum={7'd0,corrupt};
        send_byte(8'ha5);
        for(j=0;j<20;j=j+1) begin
            send_byte(JOB[j*8+:8]);
            checksum=checksum^JOB[j*8+:8];
        end
        send_byte(checksum);
    endtask
    integer jobs=0, i;
    always @(posedge clk) begin
        if (dut.cmd_valid && dut.cmd_ready) begin
            if (dut.descriptor!==JOB) $fatal(1,"descriptor mapping");
            jobs<=jobs+1;
        end
        if (!dut.rst && (dut.memory.s_axi_arid!==0 || dut.memory.s_axi_awid!==0 ||
            dut.memory.s_axi_arburst!==1 || dut.memory.s_axi_awburst!==1 ||
            dut.memory.s_axi_arsize!==6 || dut.memory.s_axi_awsize!==6 ||
            dut.memory.s_axi_wstrb!=={64{1'b1}})) $fatal(1,"MIG AXI attributes");
    end
    initial begin
        force dut.memory.init_calib_complete=0;
        repeat(5) @(negedge clk);
        if (dut.memory.aresetn!==0 || dut.memory.sys_rst!==1) $fatal(1,"reset");
        sys_rst=0;
        repeat(8) @(negedge clk);
        if ({led_ready,dut.memory.s_axi_awvalid,dut.memory.s_axi_arvalid,
             dut.memory.s_axi_wvalid}!==0 || dut.memory.aresetn!==1) $fatal(1,"pre-calibration");
        force dut.memory.init_calib_complete=1;
        repeat(3) @(negedge clk);
        if (!led_ready) $fatal(1,"ready");
        for(i=0;i<32;i=i+1) dut.memory.ddr.mem[W/64+i]={128{4'd1}};
        for(i=0;i<3;i=i+1) dut.memory.ddr.mem[A/64+i]={64{8'd4}};
        submit(0);
        if (!led_busy || led_error) $fatal(1,"job launch");
        wait(led_done || led_error);
        @(negedge clk);
        if (!led_ready || led_error || jobs!=1 || dut.memory.ddr.reads!=35 ||
            dut.memory.ddr.writes!=40 || dut.memory.ddr.bh!=dut.memory.ddr.wt)
            $fatal(1,"job completion");
        for(i=0;i<40;i=i+1)
            if (dut.memory.ddr.mem[Y/64+i]!=={64{8'd1}}) $fatal(1,"writeback %d",i);
        $display("PASS UART -> DMA -> GEMM -> AXI writeback R=35 W=40 bytes=2560");
        submit(1);
        if (led_error!==1 || led_ready || jobs!=1 || dut.memory.ddr.reads!=35 ||
            dut.memory.ddr.writes!=40) $fatal(1,"corrupt descriptor");
        force dut.memory.init_calib_complete=0;
        repeat(3) @(negedge clk);
        if (led_ready!==0 || led_error!==0 || led_done!==0) $fatal(1,"calibration lost");
        $display("V41_BOARD_PASS no VIO, calibration gate, UART, DMA, checksum rejection");
        $finish;
    end
    initial begin
        repeat(100000) @(posedge clk);
        $fatal(1,"timeout");
    end
endmodule
