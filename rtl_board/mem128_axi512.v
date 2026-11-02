// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

// Single outstanding 16-byte request -> one full-width 64-byte AXI4 beat.
// Addresses on the private bus are BYTE addresses aligned to 16. AXI AR/AW
// use 64-byte alignment and AxSIZE=6; WSTRB selects the intended 16-byte lane.
// AW and W handshakes are tracked independently; no combin ready dependence
// enters VALID. Write completion waits for B, reads wait for RLAST.
module mem128_axi512 (
    input wire clk,
    input wire rst,
    input wire req_valid,
    output wire req_ready,
    input wire req_write,
    input wire [31:0] req_addr,
    input wire [127:0] req_wdata,
    input wire [15:0] req_wstrb,
    output wire rsp_valid,
    input wire rsp_ready,
    output reg [127:0] rsp_data,
    output reg rsp_error,
    output wire [0:0] m_axi_awid,
    output wire [31:0] m_axi_awaddr,
    output wire [7:0] m_axi_awlen,
    output wire [2:0] m_axi_awsize,
    output wire [1:0] m_axi_awburst,
    output wire m_axi_awlock,
    output wire [3:0] m_axi_awcache,
    output wire [2:0] m_axi_awprot,
    output wire [3:0] m_axi_awqos,
    output wire m_axi_awvalid,
    input wire m_axi_awready,
    output wire [511:0] m_axi_wdata,
    output wire [63:0] m_axi_wstrb,
    output wire m_axi_wlast,
    output wire m_axi_wvalid,
    input wire m_axi_wready,
    input wire [0:0] m_axi_bid,
    input wire [1:0] m_axi_bresp,
    input wire m_axi_bvalid,
    output wire m_axi_bready,
    output wire [0:0] m_axi_arid,
    output wire [31:0] m_axi_araddr,
    output wire [7:0] m_axi_arlen,
    output wire [2:0] m_axi_arsize,
    output wire [1:0] m_axi_arburst,
    output wire m_axi_arlock,
    output wire [3:0] m_axi_arcache,
    output wire [2:0] m_axi_arprot,
    output wire [3:0] m_axi_arqos,
    output wire m_axi_arvalid,
    input wire m_axi_arready,
    input wire [0:0] m_axi_rid,
    input wire [511:0] m_axi_rdata,
    input wire [1:0] m_axi_rresp,
    input wire m_axi_rlast,
    input wire m_axi_rvalid,
    output wire m_axi_rready
);
    localparam [2:0] S_IDLE=0,S_WRITE=1,S_B=2,S_AR=3,S_R=4,S_REPLY=5;
    reg [2:0] bus_cs;
    reg [31:0] addr_q;
    reg [127:0] data_q;
    reg [15:0] strb_q;
    reg aw_sent_q,w_sent_q;
    assign req_ready=!rst && bus_cs==S_IDLE;
    assign rsp_valid=!rst && bus_cs==S_REPLY;
    assign m_axi_awid=0;
    assign m_axi_awaddr={addr_q[31:6],6'd0};
    assign m_axi_awlen=0;
    assign m_axi_awsize=3'd6;
    assign m_axi_awburst=2'b01;
    assign m_axi_awlock=0;
    assign m_axi_awcache=0;
    assign m_axi_awprot=0;
    assign m_axi_awqos=0;
    assign m_axi_awvalid=!rst && bus_cs==S_WRITE && !aw_sent_q;
    assign m_axi_wdata={384'd0,data_q} << {addr_q[5:4],7'd0};
    assign m_axi_wstrb={48'd0,strb_q} << {addr_q[5:4],4'd0};
    assign m_axi_wlast=1;
    assign m_axi_wvalid=!rst && bus_cs==S_WRITE && !w_sent_q;
    assign m_axi_bready=!rst && bus_cs==S_B;
    assign m_axi_arid=0;
    assign m_axi_araddr={addr_q[31:6],6'd0};
    assign m_axi_arlen=0;
    assign m_axi_arsize=3'd6;
    assign m_axi_arburst=2'b01;
    assign m_axi_arlock=0;
    assign m_axi_arcache=0;
    assign m_axi_arprot=0;
    assign m_axi_arqos=0;
    assign m_axi_arvalid=!rst && bus_cs==S_AR;
    assign m_axi_rready=!rst && bus_cs==S_R;
    always @(posedge clk) begin
        if(rst) begin
            bus_cs<=S_IDLE;
            addr_q<=0;
            data_q<=0;
            strb_q<=0;
            aw_sent_q<=0;
            w_sent_q<=0;
            rsp_data<=0;
            rsp_error<=0;
        end else begin
            case(bus_cs)
                S_IDLE: if(req_valid) begin
                    addr_q<=req_addr;
                    data_q<=req_wdata;
                    strb_q<=req_wstrb;
                    aw_sent_q<=0;
                    w_sent_q<=0;
                    rsp_data<=0;
                    rsp_error<=req_addr[3:0]!=0;
                    if(req_addr[3:0]!=0) bus_cs<=S_REPLY;
                    else bus_cs<=req_write ? S_WRITE:S_AR;
                end
                S_WRITE: begin
                    if(m_axi_awready) aw_sent_q<=1;
                    if(m_axi_wready) w_sent_q<=1;
                    if((aw_sent_q || m_axi_awready) && (w_sent_q || m_axi_wready)) bus_cs<=S_B;
                end
                S_B: if(m_axi_bvalid) begin
                    rsp_error<=m_axi_bresp!=0 || m_axi_bid!=0;
                    bus_cs<=S_REPLY;
                end
                S_AR: if(m_axi_arready) bus_cs<=S_R;
                S_R: if(m_axi_rvalid) begin
                    rsp_data<=m_axi_rdata[128*addr_q[5:4] +: 128];
                    rsp_error<=m_axi_rresp!=0 || m_axi_rid!=0 || !m_axi_rlast;
                    bus_cs<=S_REPLY;
                end
                S_REPLY: if(rsp_ready) bus_cs<=S_IDLE;
                default: bus_cs<=S_IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
