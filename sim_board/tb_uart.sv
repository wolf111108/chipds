`timescale 1ns/1ps
module tb_uart;
    localparam integer CPB=8;
    reg clk=0;always #5 clk=~clk;
    reg rst=1,rx=1,tx_valid=0;
    reg [7:0] tx_data=0;
    wire [7:0] rx_data;
    wire rx_valid,rx_error,tx_ready,tx;
    integer seen=0,errors=0;
    uart_rx #(.CLKS_PER_BIT(CPB)) receiver(.clk(clk),.rst(rst),.rx(rx),.data(rx_data),.data_valid(rx_valid),.frame_error(rx_error));
    uart_tx #(.CLKS_PER_BIT(CPB)) transmitter(.clk(clk),.rst(rst),.data(tx_data),.data_valid(tx_valid),.data_ready(tx_ready),.tx(tx));
    always @(posedge clk) if(!rst) begin
        if(rx_valid)begin
            if(seen>=256 || rx_data!==8'(seen)) $fatal(1,"UART_RX_MISMATCH byte=%0d data=%h",seen,rx_data);
            seen=seen+1;
        end
        if(rx_error)errors=errors+1;
    end
    task automatic receive_bits(input reg[7:0] data,input bit bad_stop);
        @(negedge clk);rx=0;repeat(CPB)@(negedge clk);
        for(integer b=0;b<8;b=b+1)begin rx=data[b];repeat(CPB)@(negedge clk);end
        rx=!bad_stop;repeat(CPB)@(negedge clk);rx=1;
    endtask
    task automatic check_tx(input reg[7:0] data);
        reg[9:0] expected;
        expected={1'b1,data,1'b0};
        @(negedge clk);tx_data=data;tx_valid=1;
        @(posedge clk);if(!tx_ready)$fatal(1,"UART_TX not ready");
        @(negedge clk);tx_valid=0;
        for(integer b=0;b<10;b=b+1)begin
            repeat(CPB/2-1)@(negedge clk);
            if(tx!==expected[b])$fatal(1,"UART_TX_MISMATCH data=%h bit=%0d",data,b);
            repeat(CPB-CPB/2+1)@(negedge clk);
        end
    endtask
    initial begin
        repeat(5)@(negedge clk);rst=0;
        fork
            begin
                for(integer n=0;n<256;n=n+1)receive_bits(8'(n),0);
                receive_bits(8'h47,1);repeat(CPB*4)@(negedge clk);
            end
            begin for(integer n=0;n<256;n=n+1)check_tx(8'(n));end
        join
        if(seen!=256 || errors!=1)$fatal(1,"UART accounting seen=%0d errors=%0d",seen,errors);
        @(negedge clk);rx=0;tx_valid=1;tx_data=8'ha5;
        repeat(CPB*3)@(negedge clk);rst=1;tx_valid=0;rx=1;
        repeat(3)@(negedge clk);rst=0;repeat(CPB*12)@(negedge clk);
        if(tx!==1'b1 || seen!=256)$fatal(1,"UART reset failed");
        $display("UART_PASS rx_bytes=256 tx_bytes=256 bad_stop=1 reset_cancel=1");$finish;
    end
    initial begin #2000000;$fatal(1,"UART_TIMEOUT");end
endmodule
