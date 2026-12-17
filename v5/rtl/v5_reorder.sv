// Collect one 10x1024 probability slab or one 10x256 projection.
// Native lane i, group g is column 4*i+g. Convert to K-major windows,
// token 0 in the least significant byte. Only write the selected stripe.
`timescale 1ns/1ps
module v5_reorder (
    input wire clk, rst,
    input wire sm_fire, linear_fire, start, probability,
    input wire [3:0] row,
    input wire [1:0] col, grp, sub,
    input wire [511:0] linear_data,
    input wire [127:0] sm_data,
    input wire [15:0] mask,
    input wire [10:0] base,
    output reg busy, done,
    output wire we,
    output wire [10:0] addr,
    output wire [1279:0] data
);
    reg [5:0] win;
    reg [3:0] token;
    reg [10:0] dst;
    reg [5:0] last;
    wire [5:0] wa = {sm_fire ? col : 2'b00,row};
    // Advance only once per four writes. Keep the wide read mux select
    // independent of the address counter and its replicated carry chain.
    reg [3:0] stripe;
    always @(posedge clk) begin
        if (start) stripe <= 0;
        else if (we && win[1:0]==3) stripe <= stripe+1'b1;
    end
    wire [5:0] ra = {stripe[3:2],token};
    wire [127:0] masked;
    for (genvar b=0;b<16;b=b+1)
        assign masked[b*8+:8] = mask[b] ? sm_data[b*8+:8] : 8'd0;
    wire [511:0] one_row;
    for (genvar g=0;g<4;g=g+1) begin: groups
        wire [127:0] payload[0:3];
        for (genvar s=0;s<4;s=s+1) begin: stripes
            (* ram_style="distributed" *) reg [127:0] mem[0:63];
            always @(posedge clk)
                if (grp==g && (linear_fire || (sm_fire && sub==s)))
                    mem[wa] <= sm_fire ? masked : linear_data[128*s+:128];
            assign payload[s] = mem[ra];
        end
        wire [127:0] lanes = payload[stripe[1:0]];
        for (genvar j=0;j<16;j=j+1)
            assign one_row[(4*j+g)*8+:8] = lanes[j*8+:8];
    end
    // Consume all 64 bytes from the selected stripe each cycle. Collect
    // ten rows, then write four consecutive K windows over the single port.
    // The shift registers do not need reset: every read follows ten shifts.
    reg [1279:0] windows[0:3];
    for (genvar w=0;w<4;w=w+1) begin: transpose
        for (genvar k=0;k<16;k=k+1) begin: channel
            always @(posedge clk)
                if (busy && token<10)
                    windows[w][80*k+:80] <= {one_row[128*w+8*k+:8],windows[w][80*k+8+:72]};
        end
    end
    // Drive each 80-bit write slice from a nearby copy of the phase.
    for (genvar lane=0;lane<16;lane=lane+1) begin: write_slice
        (* dont_touch = "true" *) reg [1:0] phase;
        always @(posedge clk) begin
            if (start) phase <= 0;
            else if (we) phase <= phase+1'b1;
        end
        assign data[80*lane+:80] = windows[phase][80*lane+:80];
    end
    assign we = busy && token==10;
    assign addr = dst + win;
    always @(posedge clk) begin
        done <= 0;
        if (rst) begin
            busy <= 0;
            token <= 0;
            win <= 0;
        end else if (start) begin
            busy <= 1;
            dst <= base;
            last <= probability ? 63 : 15;
            token <= 0;
            win <= 0;
        end else if (busy) begin
            if (we) begin
                if (win[1:0]==3) token <= 0;
                win <= win+1'b1;
                if (win==last) begin
                    busy <= 0;
                    done <= 1;
                end
            end else begin
                token <= token+1'b1;
            end
        end
    end
endmodule
