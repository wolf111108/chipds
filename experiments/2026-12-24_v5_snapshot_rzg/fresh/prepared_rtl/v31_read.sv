// One contiguous W or IA region at a time. Four ordered, fixed-ID bursts.
// Reserve FIFO credit at AR handshake, return credit at unpack consumption.
module v31_read (
    input wire clk, rst, start, stop_issue, throttle,
    input wire [31:0] base,
    input wire [13:0] beats,
    input wire ia, bank, raw_mode,
    output wire raw_valid,
    output wire [511:0] raw_data,
    output wire idle,
    output reg done, fault,
    output reg act_we, weight_we,
    output wire act_bank, weight_bank,
    output reg [13:0] act_addr,
    output reg [11:0] weight_addr,
    output reg [1279:0] act_data,
    output reg [1023:0] weight_data,
    output wire [31:0] araddr,
    output wire [7:0] arlen,
    output wire arvalid,
    input wire arready,
    input wire [511:0] rdata,
    input wire rlast,
    input wire rvalid,
    input wire [1:0] rresp,
    input wire rid,
    output wire rready
);
    reg active, is_ia, half_sel;
    reg [31:0] addr;
    reg [13:0] remaining, consume;
    reg [8:0] reserved;
    reg [2:0] pending;
    reg [1:0] head, tail;
    reg [6:0] lengths[0:3];
    reg [6:0] pos;
    reg offer;
    wire [6:0] boundary = 7'd64 - {1'b0,addr[11:6]};
    wire [6:0] size = remaining < boundary ? remaining[6:0] : boundary;
    assign araddr = addr;
    assign arlen = size - 1'b1;
    assign arvalid = offer;
    wire issue = arvalid && arready;
    wire [8:0] level;
    wire [511:0] fifo_data;
    reg [511:0] data;
    reg data_valid;
    wire valid;
    assign rready = pending != 0 && level < 256;
    wire take = rvalid && rready;
    wire expected_last = pos + 1'b1 == lengths[head];
    wire retire = take && expected_last;
    wire pop = valid && active;
    assign idle = !active && !offer && pending == 0;
    assign act_bank = half_sel;
    assign weight_bank = half_sel;
    v31_fifo fifo(.clk(clk),.rst(rst),.push(take),.pop(pop),.din(rdata),
                  .dout(fifo_data),.valid(valid),.level(level));

    // Break the path from the BRAM output to the wide packing muxes.
    // The unpacker always accepts a beat, including the last FIFO pop.
    always @(posedge clk) begin
        data <= fifo_data;
        data_valid <= !rst && pop;
    end

    // The score SRAM takes one native L64 word per FIFO beat.
    assign raw_valid = raw_mode && data_valid;
    assign raw_data = data;
    reg [2:0] phase;
    reg [1023:0] saved;
    reg [11:0] row;
    reg flush;
    always @(posedge clk) begin
        if (rst) begin
            active <= 0;
            remaining <= 0;
            reserved <= 0;
            pending <= 0;
            head <= 0;
            tail <= 0;
            pos <= 0;
            offer <= 0;
            fault <= 0;
            done <= 0;
            flush <= 0;
            weight_we <= 0;
            act_we <= 0;
        end else begin
            done <= flush;
            flush <= 0;
            weight_we <= 0;
            act_we <= 0;
            if (start) begin
                active <= 1;
                addr <= base;
                remaining <= beats;
                consume <= beats;
                is_ia <= ia;
                half_sel <= bank;
                phase <= 0;
                row <= 0;
            end
            if (!offer && remaining != 0 && pending < 4 &&
                reserved + size <= 256 && !stop_issue && !throttle && !fault)
                offer <= 1;
            if (issue) begin
                offer <= 0;
                lengths[tail] <= size;
                tail <= tail + 1'b1;
                addr <= addr + {size,6'b0};
                remaining <= remaining - size;
            end
            pending <= pending + issue - retire;
            reserved <= reserved + (issue ? size : 7'd0) - pop;
            if (take) begin
                if (rid || rresp != 0 || rlast != expected_last) fault <= 1;
                if (expected_last) begin
                    head <= head + 1'b1;
                    pos <= 0;
                end else pos <= pos + 1'b1;
            end
            if (data_valid) begin
                consume <= consume - 1'b1;
                if (consume == 1) begin
                    active <= 0;
                    flush <= 1;
                end
                if (raw_mode) begin
                    phase <= 0;
                end else if (!is_ia) begin
                    phase <= phase ^ 3'd1;
                    if (phase == 0) saved[511:0] <= data;
                    else begin
                        weight_we <= 1;
                        weight_data <= {data,saved[511:0]};
                        weight_addr <= row;
                        row <= row + 1'b1;
                    end
                end else begin
                    phase <= phase == 4 ? 0 : phase + 1'b1;
                    case (phase)
                        0: saved[511:0] <= data;
                        1: saved[1023:512] <= data;
                        2: begin
                            act_we <= 1;
                            act_addr <= {row[9:0],4'b0};
                            act_data <= {data[255:0],saved};
                            saved[255:0] <= data[511:256];
                            row <= row + 1'b1;
                        end
                        3: saved[767:256] <= data;
                        4: begin
                            act_we <= 1;
                            act_addr <= {row[9:0],4'b0};
                            act_data <= {data,saved[767:0]};
                            row <= row + 1'b1;
                        end
                        default: fault <= 1;
                    endcase
                end
            end
        end
    end
endmodule
