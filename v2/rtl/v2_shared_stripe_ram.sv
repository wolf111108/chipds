// File / 文件: v2_shared_stripe_ram.sv | Author: wolf111108
// One 128-bit stripe of the shared BRAM. Keep the last physical page short.
// 共享存储单条带。深度分页，每组独立寄存地址、写数据和片选，分两级寄存读回。
// Read latency: group address register, BRAM, registered page mux, registered group mux.
`timescale 1ns/1ps
`default_nettype none

module v2_shared_stripe_ram #(
    parameter integer DEPTH = 22944,
    localparam integer AW = DEPTH > 1 ? $clog2(DEPTH) : 1
) (
    input  wire             clk,
    input  wire             wr_en,
    input  wire [AW-1:0]    wr_addr,
    input  wire [127:0]     wr_data,
    input  wire             rd_en,
    input  wire [AW-1:0]    rd_addr,
    output reg  [127:0]     rd_data
);
    localparam integer PAGE_BITS = 11;
    localparam integer PAGE_ROWS = 1 << PAGE_BITS;
    localparam integer PAGES_PER_GROUP = 4;
    localparam integer GROUP_BITS = PAGE_BITS + 2;
    localparam integer PAGES = (DEPTH + PAGE_ROWS-1) / PAGE_ROWS;
    localparam integer GROUPS = (PAGES + PAGES_PER_GROUP-1) / PAGES_PER_GROUP;
    localparam integer GROUP_AW = GROUPS > 1 ? $clog2(GROUPS) : 1;
    localparam integer LOCAL_AW = AW < PAGE_BITS ? AW : PAGE_BITS;

    wire [GROUP_AW-1:0] wr_group = GROUP_AW'(wr_addr >> GROUP_BITS);
    wire [GROUP_AW-1:0] rd_group = GROUP_AW'(rd_addr >> GROUP_BITS);
    wire [1:0] wr_page = 2'(wr_addr >> PAGE_BITS);
    wire [1:0] rd_page = 2'(rd_addr >> PAGE_BITS);

    // Match group selection to the return from the registered page mux.
    reg [GROUP_AW-1:0] group_addr_q, group_ram_q, group_mux_q;
    wire [128*GROUPS-1:0] group_data;
    always @(posedge clk) begin
        group_addr_q <= rd_group;
        group_ram_q <= group_addr_q;
        group_mux_q <= group_ram_q;
        rd_data <= group_data[128*group_mux_q +: 128];
    end

    genvar g, p;
    generate for (g = 0; g < GROUPS; g = g+1) begin : g_group
        localparam integer PAGES_LEFT = PAGES - PAGES_PER_GROUP*g;
        localparam integer PAGE_COUNT = PAGES_LEFT < PAGES_PER_GROUP ? PAGES_LEFT : PAGES_PER_GROUP;
        localparam integer SELECT_AW = PAGE_COUNT > 1 ? $clog2(PAGE_COUNT) : 1;
        wire local_wr = wr_en && wr_group == GROUP_AW'(g);
        wire local_rd = rd_en && rd_group == GROUP_AW'(g);
        reg [LOCAL_AW-1:0] wr_index_q, rd_index_q;
        reg [127:0] wr_data_q;
        reg [SELECT_AW-1:0] page_addr_q, page_ram_q;
        wire [128*PAGE_COUNT-1:0] page_data;
        reg [127:0] group_data_q;

        // Different groups retain different addresses and payloads. The local
        // registers fan out to at most four pages of RAM primitives.
        always @(posedge clk) begin
            if (local_wr) begin
                wr_index_q <= LOCAL_AW'(wr_addr);
                wr_data_q <= wr_data;
            end
            if (local_rd) begin
                rd_index_q <= LOCAL_AW'(rd_addr);
                page_addr_q <= SELECT_AW'(rd_page);
            end
            page_ram_q <= page_addr_q;
            group_data_q <= page_data[128*page_ram_q +: 128];
        end
        assign group_data[128*g +: 128] = group_data_q;

        for (p = 0; p < PAGE_COUNT; p = p+1) begin : g_page
            localparam integer ROWS_LEFT = DEPTH - (g*PAGES_PER_GROUP+p)*PAGE_ROWS;
            localparam integer ROWS = ROWS_LEFT < PAGE_ROWS ? ROWS_LEFT : PAGE_ROWS;
            localparam integer PAGE_AW = ROWS > 1 ? $clog2(ROWS) : 1;
            reg wr_q, rd_q;
            (* ram_style = "block" *) reg [127:0] memory [0:ROWS-1];
            reg [127:0] ram_q;
            always @(posedge clk) begin
                wr_q <= local_wr && wr_page == 2'(p);
                rd_q <= local_rd && rd_page == 2'(p);
                if (wr_q)
                    memory[PAGE_AW'(wr_index_q)] <= wr_data_q;
                if (rd_q)
                    ram_q <= memory[PAGE_AW'(rd_index_q)];
            end
            assign page_data[128*p +: 128] = ram_q;
        end
    end endgenerate
endmodule

`default_nettype wire
