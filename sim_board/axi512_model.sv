// Simulation-only AXI4 single-beat memory; independent AW/W backpressure.
`timescale 1ns/1ps
module axi512_model #(parameter integer BYTES=1048576)(
    input wire clk,rst,
    input wire fault_enable,
    input wire [31:0] fault_addr,
    input wire [0:0] m_axi_awid,
    input wire [31:0] m_axi_awaddr,
    input wire [7:0] m_axi_awlen,
    input wire [2:0] m_axi_awsize,
    input wire [1:0] m_axi_awburst,
    input wire m_axi_awlock,
    input wire [3:0] m_axi_awcache,
    input wire [2:0] m_axi_awprot,
    input wire [3:0] m_axi_awqos,
    input wire m_axi_awvalid,
    output wire m_axi_awready,
    input wire [511:0] m_axi_wdata,
    input wire [63:0] m_axi_wstrb,
    input wire m_axi_wlast,
    input wire m_axi_wvalid,
    output wire m_axi_wready,
    output wire [0:0] m_axi_bid,
    output wire [1:0] m_axi_bresp,
    output wire m_axi_bvalid,
    input wire m_axi_bready,
    input wire [0:0] m_axi_arid,
    input wire [31:0] m_axi_araddr,
    input wire [7:0] m_axi_arlen,
    input wire [2:0] m_axi_arsize,
    input wire [1:0] m_axi_arburst,
    input wire m_axi_arlock,
    input wire [3:0] m_axi_arcache,
    input wire [2:0] m_axi_arprot,
    input wire [3:0] m_axi_arqos,
    input wire m_axi_arvalid,
    output wire m_axi_arready,
    output wire [0:0] m_axi_rid,
    output wire [511:0] m_axi_rdata,
    output wire [1:0] m_axi_rresp,
    output wire m_axi_rlast,
    output wire m_axi_rvalid,
    input wire m_axi_rready
);
    reg [7:0] mem[0:BYTES-1];
    reg [31:0] rng=1,awaddr_q,araddr_q;
    reg [511:0] wdata_q,rdata_q;
    reg [63:0] wstrb_q;
    reg aw_q,w_q,ar_q,bvalid_q,rvalid_q;
    reg [1:0] bresp_q,rresp_q;
    integer seed=1,unused;
    integer aw_first=0,w_first=0,reads=0,writes=0;
    initial begin
        unused=$value$plusargs("SEED=%d",seed);
        rng=32'(seed==0?1:seed);
        for(integer i=0;i<BYTES;i=i+1) mem[i]=8'ha5;
    end
    assign m_axi_awready=!rst && !aw_q && !bvalid_q && rng[2];
    assign m_axi_wready=!rst && !w_q && !bvalid_q && rng[4];
    assign m_axi_arready=!rst && !ar_q && !rvalid_q && rng[6];
    assign m_axi_bvalid=!rst && bvalid_q;
    assign m_axi_bresp=bresp_q;
    assign m_axi_bid=0;
    assign m_axi_rvalid=!rst && rvalid_q;
    assign m_axi_rresp=rresp_q;
    assign m_axi_rid=0;
    assign m_axi_rlast=1;
    assign m_axi_rdata=rdata_q;
    always @(posedge clk) begin
        rng<={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
        if(rst) begin
            aw_q<=0;w_q<=0;ar_q<=0;bvalid_q<=0;rvalid_q<=0;
            awaddr_q<=0;araddr_q<=0;wdata_q<=0;wstrb_q<=0;rdata_q<=0;bresp_q<=0;rresp_q<=0;
        end else begin
            if(m_axi_awvalid && m_axi_awready) begin
                if(m_axi_awid!=0 || m_axi_awlen!=0 || m_axi_awsize!=6 || m_axi_awburst!=1 || m_axi_awaddr[5:0]!=0)
                    $fatal(1,"AXI model: illegal write address fields");
                aw_q<=1;awaddr_q<=m_axi_awaddr;
                if(!w_q && !(m_axi_wvalid && m_axi_wready)) aw_first<=aw_first+1;
            end
            if(m_axi_wvalid && m_axi_wready) begin
                if(!m_axi_wlast) $fatal(1,"AXI model: missing WLAST");
                w_q<=1;wdata_q<=m_axi_wdata;wstrb_q<=m_axi_wstrb;
                if(!aw_q && !(m_axi_awvalid && m_axi_awready)) w_first<=w_first+1;
            end
            if(aw_q && w_q && !bvalid_q && rng[8]) begin
                aw_q<=0;w_q<=0;bvalid_q<=1;writes<=writes+1;
                bresp_q<=(awaddr_q>=BYTES || (fault_enable && awaddr_q[31:6]==fault_addr[31:6])) ? 2'b10:2'b00;
                if(awaddr_q<BYTES && !(fault_enable && awaddr_q[31:6]==fault_addr[31:6]))
                    for(integer b=0;b<64;b=b+1) if(wstrb_q[b]) mem[awaddr_q+b]<=wdata_q[b*8 +: 8];
            end
            if(m_axi_bvalid && m_axi_bready) bvalid_q<=0;
            if(m_axi_arvalid && m_axi_arready) begin
                if(m_axi_arid!=0 || m_axi_arlen!=0 || m_axi_arsize!=6 || m_axi_arburst!=1 || m_axi_araddr[5:0]!=0)
                    $fatal(1,"AXI model: illegal read address fields");
                ar_q<=1;araddr_q<=m_axi_araddr;
            end
            if(ar_q && !rvalid_q && rng[10]) begin
                ar_q<=0;rvalid_q<=1;reads<=reads+1;rdata_q<=0;
                rresp_q<=(araddr_q>=BYTES || (fault_enable && araddr_q[31:6]==fault_addr[31:6])) ? 2'b10:2'b00;
                if(araddr_q<BYTES && !(fault_enable && araddr_q[31:6]==fault_addr[31:6]))
                    for(integer b=0;b<64;b=b+1) rdata_q[b*8 +: 8]<=mem[araddr_q+b];
            end
            if(m_axi_rvalid && m_axi_rready) rvalid_q<=0;
        end
    end
endmodule
