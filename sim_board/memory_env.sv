`timescale 1ns/1ps
module memory_env #(parameter integer AXI=0,parameter integer BYTES=1048576)(
    input wire clk,rst,req_valid,
    output wire req_ready,
    input wire req_write,
    input wire [31:0] req_addr,
    input wire [127:0] req_wdata,
    input wire [15:0] req_wstrb,
    output wire rsp_valid,
    input wire rsp_ready,
    output wire [127:0] rsp_data,
    output wire rsp_error,
    input wire fault_enable,
    input wire [31:0] fault_addr
);
    wire [176:0] req_payload={req_write,req_addr,req_wdata,req_wstrb};
    wire [128:0] rsp_payload={rsp_error,rsp_data};
    rv_check #(.WIDTH(177)) req_hold(.clk(clk),.rst(rst),.valid(req_valid),.ready(req_ready),.payload(req_payload));
    rv_check #(.WIDTH(129)) rsp_hold(.clk(clk),.rst(rst),.valid(rsp_valid),.ready(rsp_ready),.payload(rsp_payload));
    integer outstanding=0,accepted=0,responded=0,cancelled=0;
    always @(posedge clk) begin
        if(rst) begin cancelled<=cancelled+outstanding;outstanding<=0;end
        else begin
            case({req_valid&&req_ready,rsp_valid&&rsp_ready})
                2'b10:outstanding<=outstanding+1;
                2'b01:outstanding<=outstanding-1;
            endcase
            if(req_valid&&req_ready) accepted<=accepted+1;
            if(rsp_valid&&rsp_ready) begin
                responded<=responded+1;
                if(outstanding!=1) $fatal(1,"MEM_ACCOUNTING response without ownership");
            end
            if(outstanding<0 || outstanding>1) $fatal(1,"MEM_ACCOUNTING outstanding count invalid");
        end
    end
    generate if(AXI==0) begin:g_private
        mem_model #(.BYTES(BYTES)) u_mem_model (
            .clk(clk),.rst(rst),.req_valid(req_valid),.req_ready(req_ready),.req_write(req_write),
            .req_addr(req_addr),.req_wdata(req_wdata),.req_wstrb(req_wstrb),
            .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_data(rsp_data),.rsp_error(rsp_error),
            .fault_enable(fault_enable),.fault_addr(fault_addr)
        );
    end else begin:g_axi
    wire [0:0] m_axi_awid;
    wire [31:0] m_axi_awaddr;
    wire [7:0] m_axi_awlen;
    wire [2:0] m_axi_awsize;
    wire [1:0] m_axi_awburst;
    wire m_axi_awlock;
    wire [3:0] m_axi_awcache;
    wire [2:0] m_axi_awprot;
    wire [3:0] m_axi_awqos;
    wire m_axi_awvalid;
    wire m_axi_awready;
    wire [511:0] m_axi_wdata;
    wire [63:0] m_axi_wstrb;
    wire m_axi_wlast;
    wire m_axi_wvalid;
    wire m_axi_wready;
    wire [0:0] m_axi_bid;
    wire [1:0] m_axi_bresp;
    wire m_axi_bvalid;
    wire m_axi_bready;
    wire [0:0] m_axi_arid;
    wire [31:0] m_axi_araddr;
    wire [7:0] m_axi_arlen;
    wire [2:0] m_axi_arsize;
    wire [1:0] m_axi_arburst;
    wire m_axi_arlock;
    wire [3:0] m_axi_arcache;
    wire [2:0] m_axi_arprot;
    wire [3:0] m_axi_arqos;
    wire m_axi_arvalid;
    wire m_axi_arready;
    wire [0:0] m_axi_rid;
    wire [511:0] m_axi_rdata;
    wire [1:0] m_axi_rresp;
    wire m_axi_rlast;
    wire m_axi_rvalid;
    wire m_axi_rready;
        mem128_axi512 u_mem128_axi512 (
            .clk(clk),.rst(rst),.req_valid(req_valid),.req_ready(req_ready),.req_write(req_write),
            .req_addr(req_addr),.req_wdata(req_wdata),.req_wstrb(req_wstrb),
            .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_data(rsp_data),.rsp_error(rsp_error),
            .m_axi_awid(m_axi_awid),
            .m_axi_awaddr(m_axi_awaddr),
            .m_axi_awlen(m_axi_awlen),
            .m_axi_awsize(m_axi_awsize),
            .m_axi_awburst(m_axi_awburst),
            .m_axi_awlock(m_axi_awlock),
            .m_axi_awcache(m_axi_awcache),
            .m_axi_awprot(m_axi_awprot),
            .m_axi_awqos(m_axi_awqos),
            .m_axi_awvalid(m_axi_awvalid),
            .m_axi_awready(m_axi_awready),
            .m_axi_wdata(m_axi_wdata),
            .m_axi_wstrb(m_axi_wstrb),
            .m_axi_wlast(m_axi_wlast),
            .m_axi_wvalid(m_axi_wvalid),
            .m_axi_wready(m_axi_wready),
            .m_axi_bid(m_axi_bid),
            .m_axi_bresp(m_axi_bresp),
            .m_axi_bvalid(m_axi_bvalid),
            .m_axi_bready(m_axi_bready),
            .m_axi_arid(m_axi_arid),
            .m_axi_araddr(m_axi_araddr),
            .m_axi_arlen(m_axi_arlen),
            .m_axi_arsize(m_axi_arsize),
            .m_axi_arburst(m_axi_arburst),
            .m_axi_arlock(m_axi_arlock),
            .m_axi_arcache(m_axi_arcache),
            .m_axi_arprot(m_axi_arprot),
            .m_axi_arqos(m_axi_arqos),
            .m_axi_arvalid(m_axi_arvalid),
            .m_axi_arready(m_axi_arready),
            .m_axi_rid(m_axi_rid),
            .m_axi_rdata(m_axi_rdata),
            .m_axi_rresp(m_axi_rresp),
            .m_axi_rlast(m_axi_rlast),
            .m_axi_rvalid(m_axi_rvalid),
            .m_axi_rready(m_axi_rready)
        );
        axi512_model #(.BYTES(BYTES)) u_axi512_model (
            .clk(clk),.rst(rst),.fault_enable(fault_enable),.fault_addr(fault_addr),
            .m_axi_awid(m_axi_awid),
            .m_axi_awaddr(m_axi_awaddr),
            .m_axi_awlen(m_axi_awlen),
            .m_axi_awsize(m_axi_awsize),
            .m_axi_awburst(m_axi_awburst),
            .m_axi_awlock(m_axi_awlock),
            .m_axi_awcache(m_axi_awcache),
            .m_axi_awprot(m_axi_awprot),
            .m_axi_awqos(m_axi_awqos),
            .m_axi_awvalid(m_axi_awvalid),
            .m_axi_awready(m_axi_awready),
            .m_axi_wdata(m_axi_wdata),
            .m_axi_wstrb(m_axi_wstrb),
            .m_axi_wlast(m_axi_wlast),
            .m_axi_wvalid(m_axi_wvalid),
            .m_axi_wready(m_axi_wready),
            .m_axi_bid(m_axi_bid),
            .m_axi_bresp(m_axi_bresp),
            .m_axi_bvalid(m_axi_bvalid),
            .m_axi_bready(m_axi_bready),
            .m_axi_arid(m_axi_arid),
            .m_axi_araddr(m_axi_araddr),
            .m_axi_arlen(m_axi_arlen),
            .m_axi_arsize(m_axi_arsize),
            .m_axi_arburst(m_axi_arburst),
            .m_axi_arlock(m_axi_arlock),
            .m_axi_arcache(m_axi_arcache),
            .m_axi_arprot(m_axi_arprot),
            .m_axi_arqos(m_axi_arqos),
            .m_axi_arvalid(m_axi_arvalid),
            .m_axi_arready(m_axi_arready),
            .m_axi_rid(m_axi_rid),
            .m_axi_rdata(m_axi_rdata),
            .m_axi_rresp(m_axi_rresp),
            .m_axi_rlast(m_axi_rlast),
            .m_axi_rvalid(m_axi_rvalid),
            .m_axi_rready(m_axi_rready)
        );
        rv_check #(.WIDTH(32)) aw_hold(.clk(clk),.rst(rst),.valid(m_axi_awvalid),.ready(m_axi_awready),.payload(m_axi_awaddr));
        rv_check #(.WIDTH(576)) w_hold(.clk(clk),.rst(rst),.valid(m_axi_wvalid),.ready(m_axi_wready),.payload({m_axi_wstrb,m_axi_wdata}));
        rv_check #(.WIDTH(32)) ar_hold(.clk(clk),.rst(rst),.valid(m_axi_arvalid),.ready(m_axi_arready),.payload(m_axi_araddr));
        final begin
            $display("AXI_ORDER_COVERAGE aw_first=%0d w_first=%0d reads=%0d writes=%0d",
                u_axi512_model.aw_first,u_axi512_model.w_first,u_axi512_model.reads,u_axi512_model.writes);
        end
    end endgenerate
endmodule
