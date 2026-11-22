// =====================================================================
// chipds VC709 bring-up v1, 2026-11-02. Maintainer: wolf111108/chipds.
// Contract: docs/board_v1/PROTOCOL.md. Clock: rising edge; reset: sync high.
// Verification: python sim_board/run.py. Git history records revisions.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none

`include "config_v2.vh"
// One sequential program, 64-byte instructions, 16-byte memory transfers.
// The instruction RAM belongs to the board platform. DMA and dispatch live
// inside this NPU, so UART/MIG can be replaced without modifying operators.
// Responses must arrive >=1 edge after requests and hold under backpressure.
module npu_core #(
    parameter integer IMEM_WORDS=256,
    parameter integer MEM_BYTES=1048576,
    parameter integer USE_DIV_IP=0
) (
    input wire clk,
    input wire rst,
    input wire run_valid,
    output wire run_ready,
    input wire [31:0] start_pc,
    output wire busy,
    output reg done,
    output reg [31:0] error_code,
    output reg [31:0] pc,
    output reg [31:0] retired,
    output wire imem_en,
    output wire [31:0] imem_addr,
    input wire imem_valid,
    input wire [127:0] imem_data,
    input wire imem_initialized,
    output wire mem_valid,
    input wire mem_ready,
    output wire mem_write,
    output wire [31:0] mem_addr,
    output wire [127:0] mem_wdata,
    output wire [15:0] mem_wstrb,
    input wire mem_rsp_valid,
    output wire mem_rsp_ready,
    input wire [127:0] mem_rdata,
    input wire mem_error
);
    localparam [4:0] S_IDLE=0,S_FETCH=1,S_FETCH_WAIT=2,S_DECODE=3,
        S_LOAD_READ=4,S_LOAD_WAIT=5,S_LOAD_SEND=6,S_LOAD_ACK=7,
        S_G_CMD=8,S_G_STREAM=9,S_WRITE=10,S_WRITE_WAIT=11,S_G_STATUS=12,
        S_SM_CMD=13,S_SM_READ=14,S_SM_WAIT=15,S_SM_FEED=16,S_SM_STREAM=17,
        S_RETIRE=18,S_FAIL=19;
    reg [4:0] npu_cs;
    reg run_clear_q;
    reg [511:0] instruction_q;
    reg [1:0] fetch_word_q,region_q;
    reg [31:0] src_q,dst_q,count_q,index_q,local_word_q;
    reg [127:0] read_q,pack_q,gemm_cmd_q;
    reg [15:0] strb_q;
    reg [4:0] fill_q;
    reg [3:0] input_byte_q;
    reg [31:0] input_count_q,output_count_q,expected_q;
    reg soft_q,last_chunk_q;
    wire [7:0] opcode=instruction_q[7:0];
    wire [31:0] ins_src=instruction_q[63:32];
    wire [31:0] ins_dst=instruction_q[95:64];
    wire [31:0] ins_count=instruction_q[127:96];
    wire [127:0] ins_cmd=instruction_q[255:128];
    wire [3:0] ins_m=ins_cmd[91:88];
    wire [8:0] ins_n=ins_cmd[100:92];
    wire [12:0] ins_outputs=ins_m*ins_n;
    reg [31:0] region_words;
    always @(*) begin
        region_words=0;
        case(instruction_q[23:16])
            0: region_words=6*48*`V2_P/4;
            1: region_words=48*`V2_P/8;
            2: region_words=`V2_K_MAX*((`V2_C+31)/32);
            3: region_words=`V2_C/2;
            default: region_words=0;
        endcase
    end
    // Wide bounds prevent wraparound from making invalid ranges appear valid.
    wire [36:0] load_end={5'd0,ins_src}+{1'b0,ins_count,4'b0};
    wire [32:0] local_end={5'd0,ins_dst[31:4]}+{1'b0,ins_count};
    wire [32:0] gemm_end={1'b0,ins_dst}+{20'd0,ins_outputs};
    wire [32:0] sm_in_end={1'b0,ins_src}+{1'b0,ins_count};
    wire [33:0] sm_out_end={2'd0,ins_dst}+{1'b0,ins_count,1'b0};
    wire packed_w4_op=(opcode==2) || ((opcode==1) && (instruction_q[23:16]==2));
    wire common_bad=(instruction_q[15:8]!=(packed_w4_op ? 8'd2 : 8'd1)) ||
                    (instruction_q[31:24]!=0) || (instruction_q[511:256]!=0);
    wire run_fire=run_valid && run_ready;
    // Clear children during the first fetch cycle after accepting RUN.
    wire child_rst=rst || run_clear_q || (npu_cs==S_FAIL);
    wire g_load_valid=!child_rst && (npu_cs==S_LOAD_SEND);
    wire g_load_ready,g_load_rsp_valid;
    wire g_load_rsp_ready=!child_rst && (npu_cs==S_LOAD_ACK);
    wire [161:0] g_load_payload={16'hffff,read_q,local_word_q[15:0],region_q};
    wire [25:0] g_load_rsp;
    wire g_cmd_valid=!child_rst && (npu_cs==S_G_CMD);
    wire g_cmd_ready,g_out_valid,g_status_valid,g_busy;
    wire g_out_ready=!child_rst && (npu_cs==S_G_STREAM);
    wire [90:0] g_out;
    wire [279:0] g_status;
    wire g_status_ready=!child_rst && ((npu_cs==S_G_STATUS)||(npu_cs==S_G_STREAM));
    bsc_accel_v2 #(.WEIGHT_W(4)) u_bsc_accel_v2 (
        .clk(clk),.rst(child_rst),.load_valid(g_load_valid),.load_ready(g_load_ready),
        .load_payload(g_load_payload),.load_rsp_valid(g_load_rsp_valid),
        .load_rsp_ready(g_load_rsp_ready),.load_rsp_payload(g_load_rsp),
        .cmd_valid(g_cmd_valid),.cmd_ready(g_cmd_ready),.cmd_payload(gemm_cmd_q),
        .out_valid(g_out_valid),.out_ready(g_out_ready),.out_payload(g_out),
        .status_valid(g_status_valid),.status_ready(g_status_ready),
        .status_payload(g_status),.busy(g_busy)
    );
    wire sm_cmd_valid=!child_rst && (npu_cs==S_SM_CMD);
    wire sm_cmd_ready,sm_in_ready,sm_out_valid,sm_out_last;
    wire sm_in_valid=!child_rst && (npu_cs==S_SM_FEED);
    wire signed [7:0] sm_in_data=$signed(read_q[8*input_byte_q +: 8]);
    wire [11:0] sm_out;
    wire sm_out_ready=!child_rst && (npu_cs==S_SM_STREAM);
    softmax_row #(.N_MAX(512),.USE_DIV_IP(USE_DIV_IP)) u_softmax_row (
        .clk(clk),.rst(child_rst),.cmd_valid(sm_cmd_valid),.cmd_ready(sm_cmd_ready),
        .cmd_len(count_q[9:0]),.in_valid(sm_in_valid),.in_ready(sm_in_ready),
        .in_data(sm_in_data),.out_valid(sm_out_valid),.out_ready(sm_out_ready),
        .out_data(sm_out),.out_last(sm_out_last)
    );
    assign run_ready=!rst && (npu_cs==S_IDLE);
    assign busy=npu_cs!=S_IDLE;
    assign imem_en=!rst && (npu_cs==S_FETCH) && (pc<IMEM_WORDS*16) && (pc[5:0]==0);
    assign imem_addr=pc+{26'd0,fetch_word_q,4'd0};
    assign mem_valid=!rst && ((npu_cs==S_LOAD_READ)||(npu_cs==S_SM_READ)||(npu_cs==S_WRITE));
    assign mem_write=npu_cs==S_WRITE;
    assign mem_addr=(npu_cs==S_WRITE) ? dst_q : src_q;
    assign mem_wdata=pack_q;
    assign mem_wstrb=strb_q;
    assign mem_rsp_ready=!rst && ((npu_cs==S_LOAD_WAIT)||(npu_cs==S_SM_WAIT)||(npu_cs==S_WRITE_WAIT));
    always @(posedge clk) begin
        if(rst) begin
            npu_cs<=S_IDLE;
            run_clear_q<=1'b0;
            instruction_q<=0;
            fetch_word_q<=0;
            region_q<=0;
            src_q<=0;
            dst_q<=0;
            count_q<=0;
            index_q<=0;
            local_word_q<=0;
            read_q<=0;
            pack_q<=0;
            gemm_cmd_q<=0;
            strb_q<=0;
            fill_q<=0;
            input_byte_q<=0;
            input_count_q<=0;
            output_count_q<=0;
            expected_q<=0;
            soft_q<=0;
            last_chunk_q<=0;
            done<=0;
            error_code<=0;
            pc<=0;
            retired<=0;
        end else begin
            run_clear_q<=run_fire;
            case(npu_cs)
                S_IDLE: if(run_fire) begin
                    done<=0;
                    error_code<=0;
                    pc<=start_pc;
                    retired<=0;
                    fetch_word_q<=0;
                    npu_cs<=S_FETCH;
                end
                S_FETCH: begin
                    if(pc>=IMEM_WORDS*16 || pc[5:0]!=0) begin error_code<=2;npu_cs<=S_FAIL;end
                    else npu_cs<=S_FETCH_WAIT;
                end
                S_FETCH_WAIT: if(imem_valid) begin
                    if(!imem_initialized) begin error_code<=2;npu_cs<=S_FAIL;end
                    else begin
                        instruction_q[128*fetch_word_q +: 128]<=imem_data;
                        if(fetch_word_q==3) begin fetch_word_q<=0;npu_cs<=S_DECODE;end
                        else begin fetch_word_q<=fetch_word_q+1'b1;npu_cs<=S_FETCH;end
                    end
                end
                S_DECODE: begin
                    src_q<=ins_src;
                    dst_q<=ins_dst;
                    count_q<=ins_count;
                    index_q<=0;
                    local_word_q<={4'd0,ins_dst[31:4]};
                    region_q<=instruction_q[17:16];
                    gemm_cmd_q<=ins_cmd;
                    input_byte_q<=0;
                    input_count_q<=0;
                    output_count_q<=0;
                    pack_q<=0;
                    strb_q<=0;
                    fill_q<=0;
                    last_chunk_q<=0;
                    if(common_bad) begin error_code<=1;npu_cs<=S_FAIL;end
                    else case(opcode)
                        0: begin
                            if(instruction_q[255:16]!=0) begin error_code<=1;npu_cs<=S_FAIL;end
                            else begin done<=1;npu_cs<=S_IDLE;end
                        end
                        1: begin
                            if(ins_count==0 || region_words==0 || ins_src[3:0]!=0 ||
                               ins_dst[3:0]!=0 || load_end>MEM_BYTES || local_end>region_words || ins_cmd!=0) begin
                                error_code<=3;npu_cs<=S_FAIL;
                            end else npu_cs<=S_LOAD_READ;
                        end
                        2: begin
                            soft_q<=0;
                            expected_q<={19'd0,ins_outputs};
                            if(instruction_q[23:16]!=0 || ins_src!=0 || ins_count!=0 ||
                               ins_cmd[118:115]!=4'd4 || ins_m==0 || ins_m>`V2_P || ins_n==0 || ins_n>`V2_C ||
                               ins_dst[3:0]!=0 || gemm_end>MEM_BYTES) begin
                                error_code<=3;npu_cs<=S_FAIL;
                            end else npu_cs<=S_G_CMD;
                        end
                        3: begin
                            soft_q<=1;
                            expected_q<=ins_count;
                            if(instruction_q[23:16]!=0 || ins_count==0 || ins_count>512 ||
                               ins_src[3:0]!=0 || ins_dst[3:0]!=0 || ins_cmd!=0 ||
                               sm_in_end>MEM_BYTES || sm_out_end>MEM_BYTES) begin
                                error_code<=3;npu_cs<=S_FAIL;
                            end else npu_cs<=S_SM_CMD;
                        end
                        default: begin error_code<=1;npu_cs<=S_FAIL;end
                    endcase
                end
                S_LOAD_READ: if(mem_ready) npu_cs<=S_LOAD_WAIT;
                S_LOAD_WAIT: if(mem_rsp_valid) begin
                    if(mem_error) begin error_code<=4;npu_cs<=S_FAIL;end
                    else begin read_q<=mem_rdata;npu_cs<=S_LOAD_SEND;end
                end
                S_LOAD_SEND: if(g_load_ready) npu_cs<=S_LOAD_ACK;
                S_LOAD_ACK: if(g_load_rsp_valid) begin
                    if(g_load_rsp[25:18]!=0) begin error_code<=5;npu_cs<=S_FAIL;end
                    else if(index_q+1==count_q) npu_cs<=S_RETIRE;
                    else begin
                        index_q<=index_q+1'b1;
                        local_word_q<=local_word_q+1'b1;
                        src_q<=src_q+16;
                        npu_cs<=S_LOAD_READ;
                    end
                end
                S_G_CMD: if(g_cmd_ready) npu_cs<=S_G_STREAM;
                S_G_STREAM: begin
                    if(g_status_valid) begin error_code<=32'h100+{24'd0,g_status[23:16]};npu_cs<=S_FAIL;end
                    else if(g_out_valid) begin
                        pack_q[8*fill_q +: 8]<=g_out[89:82];
                        strb_q[fill_q]<=1;
                        output_count_q<=output_count_q+1'b1;
                        fill_q<=fill_q+1'b1;
                        if(g_out[81] != (output_count_q+1==expected_q)) begin
                            error_code<=6;npu_cs<=S_FAIL;
                        end else if(fill_q==15 || g_out[81]) begin
                            last_chunk_q<=g_out[81];
                            npu_cs<=S_WRITE;
                        end
                    end
                end
                S_WRITE: if(mem_ready) npu_cs<=S_WRITE_WAIT;
                S_WRITE_WAIT: if(mem_rsp_valid) begin
                    if(mem_error) begin error_code<=4;npu_cs<=S_FAIL;end
                    else begin
                        dst_q<=dst_q+16;
                        pack_q<=0;
                        strb_q<=0;
                        fill_q<=0;
                        if(last_chunk_q) npu_cs<=soft_q ? S_RETIRE : S_G_STATUS;
                        else npu_cs<=soft_q ? S_SM_STREAM : S_G_STREAM;
                    end
                end
                S_G_STATUS: if(g_status_valid) begin
                    if(g_status[23:16]!=0) begin error_code<=32'h100+{24'd0,g_status[23:16]};npu_cs<=S_FAIL;end
                    else if(output_count_q!=expected_q || g_status[215:184]!=expected_q) begin
                        error_code<=6;npu_cs<=S_FAIL;
                    end else npu_cs<=S_RETIRE;
                end
                S_SM_CMD: if(sm_cmd_ready) npu_cs<=S_SM_READ;
                S_SM_READ: if(mem_ready) npu_cs<=S_SM_WAIT;
                S_SM_WAIT: if(mem_rsp_valid) begin
                    if(mem_error) begin error_code<=4;npu_cs<=S_FAIL;end
                    else begin read_q<=mem_rdata;input_byte_q<=0;npu_cs<=S_SM_FEED;end
                end
                S_SM_FEED: if(sm_in_ready) begin
                    input_count_q<=input_count_q+1'b1;
                    if(input_count_q+1==count_q) npu_cs<=S_SM_STREAM;
                    else if(input_byte_q==15) begin src_q<=src_q+16;npu_cs<=S_SM_READ;end
                    else input_byte_q<=input_byte_q+1'b1;
                end
                S_SM_STREAM: if(sm_out_valid) begin
                    pack_q[8*fill_q +: 16]<={4'd0,sm_out};
                    strb_q[fill_q +: 2]<=2'b11;
                    fill_q<=fill_q+2;
                    output_count_q<=output_count_q+1'b1;
                    if(sm_out_last != (output_count_q+1==expected_q)) begin error_code<=6;npu_cs<=S_FAIL;end
                    else if(fill_q==14 || sm_out_last) begin last_chunk_q<=sm_out_last;npu_cs<=S_WRITE;end
                end
                S_RETIRE: begin
                    retired<=retired+1'b1;
                    pc<=pc+64;
                    fetch_word_q<=0;
                    npu_cs<=S_FETCH;
                end
                S_FAIL: begin done<=1;npu_cs<=S_IDLE;end
                default: begin error_code<=7;npu_cs<=S_FAIL;end
            endcase
        end
    end
`ifndef SYNTHESIS
    initial begin
        if(IMEM_WORDS<4 || IMEM_WORDS%4!=0) $fatal(1,"npu_core: IMEM_WORDS must be a positive multiple of four");
        if(MEM_BYTES<64 || MEM_BYTES%64!=0) $fatal(1,"npu_core: memory aperture must be 64-byte aligned");
    end
`endif
endmodule

`default_nettype wire
