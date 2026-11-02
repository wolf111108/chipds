`timescale 1ns/1ps
interface board_host_if(input logic clk);
    logic rst=1,calibrated=1,rx_valid=0,rx_error=0,tx_ready=0;
    logic [7:0] rx_data=0;
    wire rx_ready,tx_valid;
    wire [7:0] tx_data;
    logic fault_enable=0;
    logic [31:0] fault_addr=0;
    wire npu_busy,npu_done;
    wire [31:0] npu_error;
    wire [31:0] memory_accepted,memory_responded,memory_cancelled,memory_outstanding;
    logic [255:0] received;
    integer received_count=0;
    logic [31:0] rng=1;
    integer seed=1,unused;
    initial begin unused=$value$plusargs("SEED=%d",seed);rng=32'(seed==0?1:seed);end
    always @(negedge clk) begin
        rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
        tx_ready=!rst && rng[0];
    end
    // This monitor samples the public DUT output channel independently of
    // driver progress. Receipt never assumes a fixed latency.
    always @(posedge clk) if(!rst && tx_valid && tx_ready) begin
        if(received_count>=32)$fatal(1,"UVM_UART unexpected extra response byte");
        received[8*received_count +: 8]=tx_data;
        received_count=received_count+1;
    end
    task automatic reset_bus(input int cycles);
        @(negedge clk);rst=1;rx_valid=0;received_count=0;
        repeat(cycles)@(negedge clk);rst=0;repeat(3)@(negedge clk);
    endtask
    task automatic send_byte(input logic[7:0] b);
        int t;
        @(negedge clk);rx_data=b;rx_valid=1;t=0;
        do begin @(posedge clk);t++;if(t>100000)$fatal(1,"UVM_RX_TIMEOUT");end while(!rx_ready);
        @(negedge clk);rx_valid=0;repeat(rng[2:1])@(negedge clk);
    endtask
    task automatic transfer(input logic[255:0] request);
        int t;
        @(negedge clk);received=0;received_count=0;
        for(int b=0;b<32;b++)send_byte(request[8*b +: 8]);
        t=0;
        while(received_count<32)begin
            @(negedge clk);t++;if(t>100000)$fatal(1,"UVM_REPLY_TIMEOUT");
        end
        repeat(2)@(negedge clk);
    endtask
endinterface
