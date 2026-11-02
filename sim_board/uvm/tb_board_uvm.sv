`timescale 1ns/1ps
`ifndef TB_AXI
`define TB_AXI 1
`endif
module tb_board_uvm;
    import uvm_pkg::*;
    import board_uvm_pkg::*;
    reg clk=0;always #5 clk=~clk;
    board_host_if bus(clk);
    wire mem_valid,mem_ready,mem_write,mem_rsp_valid,mem_rsp_ready,mem_error;
    wire [31:0] mem_addr;
    wire [127:0] mem_wdata,mem_rdata;
    wire [15:0] mem_wstrb;
    board_byte_top #(.GAP_CYCLES(256)) dut (
        .clk(clk),.rst(bus.rst),.calibrated(bus.calibrated),.rx_data(bus.rx_data),
        .rx_valid(bus.rx_valid),.rx_error(bus.rx_error),.rx_ready(bus.rx_ready),
        .tx_data(bus.tx_data),.tx_valid(bus.tx_valid),.tx_ready(bus.tx_ready),
        .mem_valid(mem_valid),.mem_ready(mem_ready),.mem_write(mem_write),.mem_addr(mem_addr),
        .mem_wdata(mem_wdata),.mem_wstrb(mem_wstrb),.mem_rsp_valid(mem_rsp_valid),
        .mem_rsp_ready(mem_rsp_ready),.mem_rdata(mem_rdata),.mem_error(mem_error),
        .npu_busy(bus.npu_busy),.npu_done(bus.npu_done),.npu_error(bus.npu_error)
    );
    memory_env #(.AXI(`TB_AXI)) memory (
        .clk(clk),.rst(bus.rst),.req_valid(mem_valid),.req_ready(mem_ready),.req_write(mem_write),
        .req_addr(mem_addr),.req_wdata(mem_wdata),.req_wstrb(mem_wstrb),
        .rsp_valid(mem_rsp_valid),.rsp_ready(mem_rsp_ready),.rsp_data(mem_rdata),.rsp_error(mem_error),
        .fault_enable(bus.fault_enable),.fault_addr(bus.fault_addr)
    );
    assign bus.memory_accepted=memory.accepted;
    assign bus.memory_responded=memory.responded;
    assign bus.memory_cancelled=memory.cancelled;
    assign bus.memory_outstanding=memory.outstanding;
    rv_check #(.WIDTH(8)) hold(.clk(clk),.rst(bus.rst),.valid(bus.tx_valid),.ready(bus.tx_ready),.payload(bus.tx_data));
    initial begin
        uvm_config_db#(virtual board_host_if)::set(null,"*","vif",bus);
        run_test("board_test");
    end
    initial begin #5000000000;$fatal(1,"UVM_GLOBAL_TIMEOUT");end
endmodule
