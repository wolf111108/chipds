// JTAG/VIO mailbox. Toggle request with opcode and payload stable.
// op=0: job, op=1: read one line, op=2: write one line. One owner at a time.
module v31_control(
    input wire clk, rst,
    input wire [2:0] request,
    input wire [159:0] descriptor,
    input wire [511:0] payload,
    output reg [511:0] readback,
    output wire [7:0] status,
    output wire [31:0] araddr,
    output wire [7:0] arlen,
    output wire arvalid,
    input wire arready,
    input wire [511:0] rdata,
    input wire rlast,
    input wire rvalid,
    input wire [1:0] rresp,
    input wire rid,
    output wire rready,
    output wire [31:0] awaddr,
    output wire [7:0] awlen,
    output wire awvalid,
    input wire awready,
    output wire [511:0] wdata,
    output wire wvalid,
    output wire wlast,
    input wire wready,
    input wire bvalid,
    input wire [1:0] bresp,
    input wire bid,
    output wire bready
);
    localparam IDLE=0, JOB=1, READ=2, WRITE=3, LOCKED=4;
    reg [2:0] state;
    reg ack, failed, ar, aw, wd;
    reg [31:0] addr;
    reg [511:0] line;
    wire ready, done, error;
    wire accept = state==IDLE && ready && request[0]!=ack;
    wire aligned = descriptor[5:0]==0;
    wire [1:0] op = request[2:1];
    assign status = {3'b0,state==LOCKED,!rst,failed,state!=IDLE,ack};

    wire [31:0] dma_araddr, dma_awaddr;
    wire [7:0] dma_arlen, dma_awlen;
    wire [511:0] dma_wdata;
    wire dma_arvalid, dma_awvalid, dma_wvalid, dma_wlast, dma_rready, dma_bready;
    wire manual = state==READ || state==WRITE;
    assign araddr = manual ? addr : dma_araddr;
    assign awaddr = manual ? addr : dma_awaddr;
    assign arlen = manual ? 0 : dma_arlen;
    assign awlen = manual ? 0 : dma_awlen;
    assign arvalid = manual ? ar : dma_arvalid;
    assign awvalid = manual ? aw : dma_awvalid;
    assign wvalid = manual ? wd : dma_wvalid;
    assign wdata = manual ? line : dma_wdata;
    assign wlast = manual || dma_wlast;
    assign rready = manual ? state==READ && !ar : dma_rready;
    assign bready = manual ? state==WRITE && !aw && !wd : dma_bready;

    v31_system system_i (
        .clk(clk),.rst(rst),.cmd_valid(accept && op==0),.cmd_ready(ready),
        .cmd_w(descriptor[31:0]),.cmd_a(descriptor[63:32]),.cmd_y(descriptor[95:64]),
        .cmd_k(descriptor[105:96]),.cmd_chunks(descriptor[110:106]),
        .cmd_shift(descriptor[115:111]),.cmd_groups(descriptor[123:116]),
        .cmd_reuse(descriptor[131:124]),.cmd_len(descriptor[142:132]),
        .cmd_qk(descriptor[143]),.cmd_skip(descriptor[144]),
        .busy(),.done(done),.error(error),
        .araddr(dma_araddr),
        .arlen(dma_arlen),
        .arvalid(dma_arvalid),
        .arready(arready && !manual),
        .rdata(rdata),
        .rlast(rlast),
        .rvalid(rvalid && !manual),
        .rresp(rresp),
        .rid(rid),
        .rready(dma_rready),
        .awaddr(dma_awaddr),
        .awlen(dma_awlen),
        .awvalid(dma_awvalid),
        .awready(awready && !manual),
        .wdata(dma_wdata),
        .wvalid(dma_wvalid),
        .wlast(dma_wlast),
        .wready(wready && !manual),
        .bvalid(bvalid && !manual),
        .bresp(bresp),
        .bid(bid),
        .bready(dma_bready)
    );
    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            ack <= request[0];
            failed <= 0;
            ar <= 0;
            aw <= 0;
            wd <= 0;
        end else case(state)
            IDLE: if (accept) begin
                addr <= descriptor[31:0];
                line <= payload;
                failed <= 0;
                if (op == 0) state <= JOB;
                else if (op == 3 || !aligned) begin
                    failed <= 1;
                    ack <= ~ack;
                end else if (op == 1) begin
                    state <= READ;
                    ar <= 1;
                end else begin
                    state <= WRITE;
                    aw <= 1;
                    wd <= 1;
                end
            end
            JOB: if (done || error) begin
                failed <= error;
                ack <= ~ack;
                state <= error ? LOCKED : IDLE;
            end
            READ: begin
                if (arready) ar <= 0;
                if (rvalid && rready) begin
                    readback <= rdata;
                    failed <= rid || |rresp || !rlast;
                    ack <= ~ack;
                    state <= rlast ? IDLE : LOCKED;
                end
            end
            WRITE: begin
                if (awready) aw <= 0;
                if (wready) wd <= 0;
                if (bvalid && bready) begin
                    failed <= bid || |bresp;
                    ack <= ~ack;
                    state <= IDLE;
                end
            end
            default: state <= LOCKED;
        endcase
    end
endmodule
