// AXI test slave with shared read/write service, refresh and turnaround.
// Ordered ID 0. Test memory is 1 MiB. Not a DDR PHY timing model.
module axi_ddr_model(
    input wire clk, rst, inject_r, inject_b, block_w,
    input wire [31:0] araddr,
    input wire [7:0] arlen,
    input wire arvalid,
    output wire arready,
    output wire [511:0] rdata,
    output wire rlast,
    output wire rvalid,
    output wire [1:0] rresp,
    output wire rid,
    input wire rready,
    input wire [31:0] awaddr,
    input wire [7:0] awlen,
    input wire awvalid,
    output wire awready,
    input wire [511:0] wdata,
    input wire wvalid,
    input wire wlast,
    output wire wready,
    output wire bvalid,
    output wire [1:0] bresp,
    output wire bid,
    input wire bready
);
    reg [511:0] mem[0:16383];
    integer cycle, reads, writes, max_rd, max_wr;
    integer rh, rt, wh, wt, bh;
    integer ra[0:3], nr[0:3], due[0:3];
    integer wa[0:1], nw[0:1], bdue[0:1];
    reg [31:0] rng;
    reg write_dir;
    reg early;
    reg [511:0] early_data;
    integer early_count;
    // Capture the single first beat in the slave before accepting AW.
    // Service it through the same half-duplex backend as ordinary writes.
    wire first_early = wt == 0 && !early && awvalid && awlen == 0;
    reg rv, bv;
    reg [511:0] rd;
    reg last;
    wire refresh = (cycle % 1560) < 60;
    wire want_w = wh < wt && (wvalid || early) && !block_w;
    wire want_r = rh < rt && !rv && cycle >= due[rh%4];
    wire switch_dir = write_dir ? (want_r && (!want_w || cycle%16==0)) :
                                  (want_w && (!want_r || cycle%16==0));
    wire service = !refresh && !switch_dir && rng[0];
    assign arready = rt-rh < 4 && rng[3];
    // Deliberately require WVALID before AWREADY to catch dependent VALID.
    assign awready = wt-bh < 2 && rng[5] && (wvalid || early) && !first_early;
    wire commit = want_w && write_dir && service;
    assign wready = first_early || (commit && !early);
    assign rvalid = rv;
    assign rdata = rd;
    assign rlast = last;
    assign rresp = inject_r ? 2'b10 : 2'b00;
    assign rid = 0;
    assign bvalid = bv;
    assign bresp = inject_b ? 2'b10 : 2'b00;
    assign bid = 0;
    task automatic check_addr(input [31:0] addr, input [7:0] len);
        if (addr[5:0] != 0 || addr >= 1048576 || len > 63 ||
            addr[11:6]+int'(len) >= 64)
            $fatal(1,"bad burst addr=%h len=%d",addr,len);
    endtask
    always @(posedge clk) begin
        if (rst) begin
            early<=0; early_count<=0; cycle<=0; reads<=0; writes<=0; max_rd<=0; max_wr<=0;
            rh<=0; rt<=0; wh<=0; wt<=0; bh<=0;
            rv<=0; bv<=0; rng<=32'h5aa501de; write_dir<=0;
        end else begin
            cycle <= cycle+1;
            rng <= {rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
            if (rt-rh > max_rd) max_rd <= rt-rh;
            if (wt-bh > max_wr) max_wr <= wt-bh;
            if (rt-rh > 4 || wt-bh > 2) $fatal(1,"outstanding limit");
            if (switch_dir && !refresh) write_dir <= !write_dir;
            if (arvalid && arready) begin
                check_addr(araddr,arlen);
                ra[rt%4]<=araddr>>6;
                nr[rt%4]<=arlen+1;
                due[rt%4]<=cycle+20;
                rt<=rt+1;
            end
            if (want_r && !write_dir && service) begin
                rv<=1;
                rd<=mem[ra[rh%4]];
                last<=nr[rh%4]==1;
            end
            if (rv && rready) begin
                rv<=0;
                reads<=reads+1;
                ra[rh%4]<=ra[rh%4]+1;
                nr[rh%4]<=nr[rh%4]-1;
                if (last) rh<=rh+1;
            end
            if (awvalid && awready) begin
                check_addr(awaddr,awlen);
                wa[wt%2]<=awaddr>>6;
                nw[wt%2]<=awlen+1;
                wt<=wt+1;
            end
            if (wvalid && first_early) begin
                if (!wlast) $fatal(1,"bad early WLAST");
                early<=1;
                early_data<=wdata;
                early_count<=early_count+1;
            end
            if (commit) begin
                early<=0;
                if (!early && wlast !== (nw[wh%2]==1)) $fatal(1,"bad WLAST");
                mem[wa[wh%2]]<=early ? early_data : wdata;
                writes<=writes+1;
                wa[wh%2]<=wa[wh%2]+1;
                nw[wh%2]<=nw[wh%2]-1;
                if (early || wlast) begin
                    bdue[wh%2]<=cycle+100;
                    wh<=wh+1;
                end
            end
            if (bh < wh && cycle >= bdue[bh%2]) bv<=1;
            if (bv && bready) begin
                bv<=0;
                bh<=bh+1;
            end
        end
    end
endmodule
