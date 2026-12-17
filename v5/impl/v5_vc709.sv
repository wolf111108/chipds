module v5_vc709 #(parameter integer CLKS_PER_BIT=200) (
    input wire sys_clk_p, sys_clk_n, sys_rst,
    input wire uart_rxd,
    output wire led_ready, led_busy, led_done, led_error,
    inout wire [63:0] ddr3_dq,
    inout wire [7:0] ddr3_dqs_p, ddr3_dqs_n,
    output wire [15:0] ddr3_addr,
    output wire [2:0] ddr3_ba,
    output wire ddr3_ras_n, ddr3_cas_n, ddr3_we_n, ddr3_reset_n,
    output wire [0:0] ddr3_ck_p, ddr3_ck_n, ddr3_cke, ddr3_cs_n, ddr3_odt,
    output wire [7:0] ddr3_dm
);
    wire clk, ui_rst, calibrated;
    reg aresetn=0;
    // Register the high-fanout user reset instead of distributing a
    // combinational OR from the MIG reset synchronizer across the core.
    (* max_fanout = 128 *) reg rst=1;
    always @(posedge clk) begin
        aresetn <= !ui_rst;
        rst <= ui_rst || !aresetn || !calibrated;
    end
    wire cmd_valid, cmd_ready, busy, done, error;
    wire [159:0] descriptor;
    wire [31:0] araddr;
    wire [7:0] arlen;
    wire arvalid;
    wire arready;
    wire [511:0] rdata;
    wire rlast;
    wire rvalid;
    wire [1:0] rresp;
    wire rid;
    wire rready;
    wire [31:0] awaddr;
    wire [7:0] awlen;
    wire awvalid;
    wire awready;
    wire [511:0] wdata;
    wire wvalid;
    wire wlast;
    wire wready;
    wire bvalid;
    wire [1:0] bresp;
    wire bid;
    wire bready;

    // Only the descriptor and status pass through the serial command logic.
    // AXI data goes directly between the V4.1 DMA and J1.
    v41_control #(.CLKS_PER_BIT(CLKS_PER_BIT)) command (
        .clk(clk),.rst(rst),.uart_rxd(uart_rxd),
        .descriptor(descriptor),.cmd_valid(cmd_valid),.cmd_ready(cmd_ready),
        .busy(busy),.done(done),.error(error),
        .led_ready(led_ready),.led_busy(led_busy),.led_done(led_done),.led_error(led_error)
    );
    v5_system #(.LOCAL_IA(0)) system_i (
        .local_data(1280'd0), .local_valid(1'b0), .local_ready(),
        .cmd_w(descriptor[31:0]), .cmd_a(descriptor[63:32]), .cmd_y(descriptor[130] ? {descriptor[95:70],6'd1} : 32'd0),
        .cmd_mode({descriptor[129],descriptor[98:96]}), .cmd_m(descriptor[101:99]),
        .cmd_len(descriptor[112:102]), .cmd_skip(descriptor[113]),
        .cmd_qshift(descriptor[118:114]), .cmd_vshift(descriptor[123:119]),
        .cmd_shift(descriptor[128:124]), .*
    );
    mig_j1 memory (
        .sys_clk_p(sys_clk_p),.sys_clk_n(sys_clk_n),.sys_rst(sys_rst),
        .ui_clk(clk),.ui_clk_sync_rst(ui_rst),.aresetn(aresetn),
        .init_calib_complete(calibrated),.device_temp(),.mmcm_locked(),
        .ui_addn_clk_0(),.ui_addn_clk_1(),.ui_addn_clk_2(),
        .ui_addn_clk_3(),.ui_addn_clk_4(),
        .app_sr_req(1'b0),.app_ref_req(1'b0),.app_zq_req(1'b0),
        .app_sr_active(),.app_ref_ack(),.app_zq_ack(),
        .ddr3_dq(ddr3_dq),.ddr3_dqs_p(ddr3_dqs_p),.ddr3_dqs_n(ddr3_dqs_n),
        .ddr3_addr(ddr3_addr),.ddr3_ba(ddr3_ba),.ddr3_ras_n(ddr3_ras_n),
        .ddr3_cas_n(ddr3_cas_n),.ddr3_we_n(ddr3_we_n),.ddr3_reset_n(ddr3_reset_n),
        .ddr3_ck_p(ddr3_ck_p),.ddr3_ck_n(ddr3_ck_n),.ddr3_cke(ddr3_cke),
        .ddr3_cs_n(ddr3_cs_n),.ddr3_dm(ddr3_dm),.ddr3_odt(ddr3_odt),
        .s_axi_arid(1'b0),.s_axi_awid(1'b0),
        .s_axi_arburst(2'b01),.s_axi_awburst(2'b01),
        .s_axi_arsize(3'd6),.s_axi_awsize(3'd6),.s_axi_wstrb({64{1'b1}}),
        .s_axi_arlock(1'b0),.s_axi_awlock(1'b0),
        .s_axi_arcache(4'b0011),.s_axi_awcache(4'b0011),
        .s_axi_arprot(3'b0),.s_axi_awprot(3'b0),
        .s_axi_arqos(4'b0),.s_axi_awqos(4'b0),
        .s_axi_araddr(araddr),
        .s_axi_arlen(arlen),
        .s_axi_arvalid(arvalid),
        .s_axi_arready(arready),
        .s_axi_rdata(rdata),
        .s_axi_rlast(rlast),
        .s_axi_rvalid(rvalid),
        .s_axi_rresp(rresp),
        .s_axi_rid(rid),
        .s_axi_rready(rready),
        .s_axi_awaddr(awaddr),
        .s_axi_awlen(awlen),
        .s_axi_awvalid(awvalid),
        .s_axi_awready(awready),
        .s_axi_wdata(wdata),
        .s_axi_wvalid(wvalid),
        .s_axi_wlast(wlast),
        .s_axi_wready(wready),
        .s_axi_bvalid(bvalid),
        .s_axi_bresp(bresp),
        .s_axi_bid(bid),
        .s_axi_bready(bready)
    );
endmodule
