// File-based public-interface testbench. No force/backdoor loading is used.
`timescale 1ns/1ps
`ifndef TB_AXI
`define TB_AXI 0
`endif
`ifndef TB_PHYSICAL
`define TB_PHYSICAL 0
`endif
module tb_board;
    localparam integer PHYSICAL=`TB_PHYSICAL;
    localparam integer BIT_CYCLES=8;
    reg clk=0;
    always #5 clk=~clk;
    reg rst=1,calibrated=1;
    reg [7:0] rx_data=0;
    reg rx_valid=0,rx_error=0,tx_ready=0;
    wire rx_ready,tx_valid;
    wire [7:0] tx_data;
    reg serial_rx=1;
    wire serial_tx;
    wire mem_valid,mem_ready,mem_write,mem_rsp_valid,mem_rsp_ready,mem_error;
    wire [31:0] mem_addr,npu_error;
    wire [127:0] mem_wdata,mem_rdata;
    wire [15:0] mem_wstrb;
    wire npu_busy,npu_done;
    reg fault_enable=0;
    reg [31:0] fault_addr=0;
    wire [7:0] observed_data;
    wire observed_valid,observed_error;
    generate if(PHYSICAL==0) begin:g_bytes
        board_byte_top #(.GAP_CYCLES(256)) dut (
            .clk(clk),.rst(rst),.calibrated(calibrated),.rx_data(rx_data),.rx_valid(rx_valid),.rx_error(rx_error),
            .rx_ready(rx_ready),.tx_data(tx_data),.tx_valid(tx_valid),.tx_ready(tx_ready),
            .mem_valid(mem_valid),.mem_ready(mem_ready),.mem_write(mem_write),.mem_addr(mem_addr),
            .mem_wdata(mem_wdata),.mem_wstrb(mem_wstrb),.mem_rsp_valid(mem_rsp_valid),
            .mem_rsp_ready(mem_rsp_ready),.mem_rdata(mem_rdata),.mem_error(mem_error),
            .npu_busy(npu_busy),.npu_done(npu_done),.npu_error(npu_error)
        );
        assign observed_data=tx_data;
        assign observed_valid=tx_valid && tx_ready;
        assign observed_error=0;
        assign serial_tx=1;
        rv_check #(.WIDTH(8)) tx_hold(.clk(clk),.rst(rst),.valid(tx_valid),.ready(tx_ready),.payload(tx_data));
    end else begin:g_serial
        board_uart_top #(.CLK_HZ(800000),.BAUD(100000)) dut (
            .clk(clk),.rst(rst),.calibrated(calibrated),.uart_rxd(serial_rx),.uart_txd(serial_tx),
            .mem_valid(mem_valid),.mem_ready(mem_ready),.mem_write(mem_write),.mem_addr(mem_addr),
            .mem_wdata(mem_wdata),.mem_wstrb(mem_wstrb),.mem_rsp_valid(mem_rsp_valid),
            .mem_rsp_ready(mem_rsp_ready),.mem_rdata(mem_rdata),.mem_error(mem_error),
            .npu_busy(npu_busy),.npu_done(npu_done),.npu_error(npu_error)
        );
        uart_rx #(.CLKS_PER_BIT(BIT_CYCLES)) host_receiver (
            .clk(clk),.rst(rst),.rx(serial_tx),.data(observed_data),
            .data_valid(observed_valid),.frame_error(observed_error)
        );
        assign rx_ready=1;
        assign tx_valid=0;
        assign tx_data=0;
    end endgenerate
    memory_env #(.AXI(`TB_AXI)) memory (
        .clk(clk),.rst(rst),.req_valid(mem_valid),.req_ready(mem_ready),.req_write(mem_write),
        .req_addr(mem_addr),.req_wdata(mem_wdata),.req_wstrb(mem_wstrb),
        .rsp_valid(mem_rsp_valid),.rsp_ready(mem_rsp_ready),.rsp_data(mem_rdata),.rsp_error(mem_error),
        .fault_enable(fault_enable),.fault_addr(fault_addr)
    );
    reg [255:0] received;
    integer received_count=0,frames=0,polls=0,line_number=0;
    reg [31:0] rng=32'h12345678;
    integer seed=1,unused;
    always @(negedge clk) begin
        rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
        tx_ready=!rst && rng[0];
    end
    always @(posedge clk) begin
        if(!rst && observed_error) $fatal(1,"HOST_UART framing error");
        if(!rst && observed_valid) begin
            if(received_count>=32) $fatal(1,"BOARD_MISMATCH unsolicited response byte at line %0d",line_number);
            received[received_count*8 +: 8]=observed_data;
            received_count=received_count+1;
        end
    end
    function automatic [15:0] crc_frame(input reg[255:0] frame);
        reg[15:0] crc;
        crc=16'hffff;
        for(integer b=2;b<30;b=b+1) begin
            crc=crc^{frame[b*8 +: 8],8'd0};
            for(integer bitn=0;bitn<8;bitn=bitn+1) crc=crc[15]?(crc<<1)^16'h1021:crc<<1;
        end
        return crc;
    endfunction
    task automatic send_byte(input reg[7:0] b);
        integer t;
        if(PHYSICAL) begin
            @(negedge clk);serial_rx=0;
            repeat(BIT_CYCLES) @(negedge clk);
            for(integer k=0;k<8;k=k+1) begin serial_rx=b[k];repeat(BIT_CYCLES) @(negedge clk);end
            serial_rx=1;repeat(BIT_CYCLES) @(negedge clk);
        end else begin
            @(negedge clk);rx_data=b;rx_valid=1;t=0;
            do begin @(posedge clk);t=t+1;if(t>100000) $fatal(1,"HOST_RX_TIMEOUT");end while(!rx_ready);
            @(negedge clk);rx_valid=0;
            repeat(rng[2:1]) @(negedge clk);
        end
    endtask
    task automatic transfer(input reg[255:0] request);
        integer t;
        @(negedge clk);received=0;received_count=0;
        for(integer b=0;b<32;b=b+1) send_byte(request[b*8 +: 8]);
        t=0;
        while(received_count<32) begin
            @(negedge clk);t=t+1;
            if(t>100000) $fatal(1,"BOARD_TIMEOUT line=%0d received=%0d",line_number,received_count);
        end
        // Allow physical stop bit and synchronization to drain before new frame.
        repeat(PHYSICAL?BIT_CYCLES*2:2) @(negedge clk);
        if(received[255:240]!==crc_frame(received)) $fatal(1,"BOARD_MISMATCH response CRC line=%0d",line_number);
        if(received[15:0]!==16'ha55a || received[23:16]!==8'd1 ||
           received[31:24]!==(request[31:24]|8'h80) || received[47:32]!==request[47:32] || received[95:64]!==request[95:64])
            $fatal(1,"BOARD_MISMATCH response identity line=%0d",line_number);
        frames=frames+1;
    endtask
    task automatic compare(input reg[255:0] expected,input reg[255:0] mask);
        if((received&mask)!==(expected&mask))
            $fatal(1,"BOARD_MISMATCH line=%0d got=%064h expected=%064h mask=%064h",line_number,received,expected,mask);
    endtask
    integer fd,nscan,kind,arg,ntry;
    reg [255:0] request,expected,mask;
    string traffic;
    initial begin
        unused=$value$plusargs("SEED=%d",seed);rng=32'(seed==0?1:seed);
        if(!$value$plusargs("TRAFFIC=%s",traffic)) $fatal(1,"TRAFFIC file required");
        if($test$plusargs("WAVES")) begin $dumpfile("board.vcd");$dumpvars(0,tb_board);end
        fd=$fopen(traffic,"r");if(fd==0) $fatal(1,"cannot open traffic");
        repeat(5) @(negedge clk);rst=0;
        while(!$feof(fd)) begin
            nscan=$fscanf(fd,"%d %d %h %h %h\n",kind,arg,request,expected,mask);
            if(nscan!=5) $fatal(1,"malformed traffic after line=%0d",line_number);
            line_number=line_number+1;
            if($test$plusargs("PROGRESS") && (line_number%100==0)) $display("PROGRESS line=%0d time=%0t",line_number,$time);
            case(kind)
                0:begin transfer(request);compare(expected,mask);end
                1:begin
                    ntry=0;
                    do begin
                        transfer(request);ntry=ntry+1;polls=polls+1;
                        if(received[63:48]!=0) $fatal(1,"POLL protocol error");
                        if(ntry>arg) $fatal(1,"POLL_TIMEOUT line=%0d",line_number);
                        repeat(20) @(negedge clk);
                    end while(received[96]);
                    compare(expected,mask);
                end
                2:begin
                    @(negedge clk);rst=1;rx_valid=0;serial_rx=1;received_count=0;
                    repeat(arg) @(negedge clk);rst=0;repeat(3) @(negedge clk);
                end
                3:repeat(arg) @(negedge clk);
                4:begin @(negedge clk);calibrated=arg!=0;end
                5:begin @(negedge clk);fault_enable=arg!=0;fault_addr=request[31:0];end
                6:begin received_count=0;for(integer b=0;b<arg;b=b+1) send_byte(request[b*8 +: 8]);end
                7:begin @(negedge clk);rx_error=1;@(negedge clk);rx_error=0;end
                default:$fatal(1,"unknown traffic operation");
            endcase
        end
        $fclose(fd);
        repeat(10) @(negedge clk);
        if(npu_busy || memory.outstanding!=0 || memory.accepted!=memory.responded+memory.cancelled)
            $fatal(1,"END_ACCOUNTING failure");
        $display("BOARD_PASS physical=%0d axi=%0d script_steps=%0d frames=%0d polls=%0d memory_requests=%0d responses=%0d cancelled=%0d",
                 PHYSICAL,`TB_AXI,line_number,frames,polls,memory.accepted,memory.responded,memory.cancelled);
        $finish;
    end
    initial begin #5000000000;$fatal(1,"GLOBAL_TIMEOUT");end
endmodule
