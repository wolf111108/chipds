// Appended to the generated mig_j1 port declaration by check_board.sh.
assign ui_clk = sys_clk_p;
assign ui_clk_sync_rst = sys_rst;
axi_ddr_model ddr(
    .clk(ui_clk),.rst(!aresetn),.inject_r(1'b0),.inject_b(1'b0),.block_w(1'b0),
    .araddr(s_axi_araddr),.arlen(s_axi_arlen),.arvalid(s_axi_arvalid),.arready(s_axi_arready),
    .rdata(s_axi_rdata),.rlast(s_axi_rlast),.rvalid(s_axi_rvalid),.rready(s_axi_rready),
    .rid(s_axi_rid),.rresp(s_axi_rresp),
    .awaddr(s_axi_awaddr),.awlen(s_axi_awlen),.awvalid(s_axi_awvalid),.awready(s_axi_awready),
    .wdata(s_axi_wdata),.wlast(s_axi_wlast),.wvalid(s_axi_wvalid),.wready(s_axi_wready),
    .bvalid(s_axi_bvalid),.bready(s_axi_bready),.bid(s_axi_bid),.bresp(s_axi_bresp)
);
