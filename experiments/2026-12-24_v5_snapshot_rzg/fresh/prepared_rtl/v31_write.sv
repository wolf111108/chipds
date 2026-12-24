// Buffered AXI writes. Each burst is fully buffered before either VALID.
// AW and W advance independently. Up to two bursts await their B responses.
module v31_write (
    input wire clk, rst, start, stop_issue, qk,
    input wire [31:0] base,
    input wire [23:0] beats,
    input wire bypass_valid, sm_out_valid,
    input wire [511:0] bypass_int8_vec,
    input wire [127:0] sm_out_int8_vec,
    input wire [15:0] sm_out_mask,
    output wire bypass_ready, sm_out_ready,
    output wire idle,
    output reg done, fault, throttle,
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
    reg [31:0] addr;
    reg [23:0] remaining;
    reg [1:0] pending, sub;
    reg [383:0] pack_q;
    reg send_addr, send_data;
    reg [6:0] left;
    wire [8:0] level;
    wire [127:0] masked;
    for (genvar i=0; i<16; i=i+1)
        assign masked[i*8+:8] = sm_out_mask[i] ? sm_out_int8_vec[i*8+:8] : 8'd0;
    assign bypass_ready = !qk && level < 256;
    assign sm_out_ready = qk && (sub != 3 || level < 256);
    wire sm_fire = sm_out_valid && sm_out_ready;
    wire push = (bypass_valid && bypass_ready) || (sm_fire && sub == 3);
    wire [511:0] din = qk ? {masked,pack_q} : bypass_int8_vec;
    wire valid;
    wire pop = wvalid && wready;
    v31_fifo fifo(.clk(clk),.rst(rst),.push(push),.pop(pop),.din(din),
                  .dout(wdata),.valid(valid),.level(level));
    wire [6:0] boundary = 7'd64 - {1'b0,addr[11:6]};
    wire [6:0] size = remaining < boundary ? remaining[6:0] : boundary;
    assign awaddr = addr;
    assign awlen = size - 1'b1;
    assign awvalid = send_addr;
    assign wvalid = send_data && valid;
    assign wlast = left == 1;
    assign bready = pending != 0;
    wire accepted = awvalid && awready;
    wire response = bvalid && bready;
    wire finish = (send_addr || send_data) && (!send_addr || accepted) &&
                  (!send_data || (pop && wlast));
    assign idle = !send_addr && !send_data && pending == 0;
    always @(posedge clk) begin
        if (rst) begin
            sub <= 0;
            send_addr <= 0;
            send_data <= 0;
            remaining <= 0;
            pending <= 0;
            fault <= 0;
            done <= 0;
            throttle <= 0;
        end else begin
            done <= 0;
            if (level >= 192) throttle <= 1;
            else if (level < 128) throttle <= 0;
            if (sm_fire) begin
                sub <= sub + 1'b1;
                if (sub != 3) pack_q[sub*128+:128] <= masked;
            end
            if (start) begin
                addr <= base;
                remaining <= beats;
            end
            if (!send_addr && !send_data && remaining != 0 && level >= size &&
                pending < 2 && !stop_issue && !fault) begin
                send_addr <= 1;
                send_data <= 1;
                left <= size;
            end
            if (accepted) send_addr <= 0;
            if (pop) begin
                left <= left - 1'b1;
                if (wlast) send_data <= 0;
            end
            if (finish) begin
                remaining <= remaining - size;
                addr <= addr + {size,6'b0};
            end
            pending <= pending + accepted - response;
            if (response) begin
                if (bid || bresp != 0) fault <= 1;
                if (pending == 1 && remaining == 0) done <= 1;
            end
        end
    end
endmodule
