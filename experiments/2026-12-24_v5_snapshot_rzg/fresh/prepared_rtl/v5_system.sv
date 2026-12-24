// One command benchmarks one operator. No dependence on a prior command.
// AXI payloads use the V4.1 64-byte beat convention.
`timescale 1ns/1ps
module v5_system #(parameter integer TIMEOUT_BITS=24, parameter bit LOCAL_IA=0) (
    input wire clk, rst,
    // Local producer fills the same SRAM ports as the optional board loader.
    // One 160 B window per beat, or a 64 B score word in the low bits.
    input wire [1279:0] local_data,
    input wire local_valid,
    output wire local_ready,
    input wire cmd_valid,
    output wire cmd_ready,
    input wire [31:0] cmd_w, cmd_a, cmd_y, // cmd_y: optional aligned next W base + 1
    input wire [3:0] cmd_mode,
    input wire [2:0] cmd_m,
    input wire [4:0] cmd_qshift, cmd_vshift, cmd_shift,
    input wire [10:0] cmd_len,
    input wire cmd_skip,
    output wire busy, done, error,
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
    localparam QK=0, SM=1, Q=2, K=3, O=4, GATE=5, DOWN=6, V=7, UP=8, PV=9;
    localparam IDLE=0, CHECK=1, LAUNCH=2, LOAD_A=3, WAIT_A=4,
        WAIT_W=5, COMPUTE=6, DRAIN=7, COMMIT=8, MAX_WAIT=9, NORMALIZE=10,
        WAIT_SM=11, QK_TAIL=12, WAIT_PACK=14, NEXT_M=15,
        SUCCESS=16, REJECT=17, FAILED=18, DECODE=19;
    reg [4:0] state;
    reg [1:0] plane, chunk;
    reg [2:0] rows, delay_q;
    reg [5:0] m;
    reg [10:0] local_index;
    reg [3:0] mode, n;
    reg [4:0] shift, weight_id, fetch_id;
    // D1/D2 reload the same 128 KiB B bank once per M slab.
    // Separate producer and consumer sequence numbers preserve ping-pong DMA.
    reg [6:0] loaded, consumed;
    reg [5:0] fetch_m;
    reg [7:0] score_addr;
    reg [10:0] len;
    reg [31:0] abase, wbase, next_w;
    reg skip, second_a, fetching;
    // A one-entry, one-successor hint. Only the next accepted task can hit.
    // Source weights must stay immutable until that task starts.
    reg first_bank, hint_enable, hint_inflight, cached, cached_bank;
    reg [31:0] hint_base, cached_base;

    reg [TIMEOUT_BITS-1:0] watchdog;
    assign cmd_ready = !rst && state==IDLE;
    assign busy = state!=IDLE && state!=SUCCESS && state!=FAILED && state!=REJECT;
    assign done = state==SUCCESS;
    assign error = state==FAILED || state==REJECT;
    wire sm = mode==SM;
    wire cache_hit = 1'b0;
    wire dot = mode==QK;
    wire probability = dot || sm;
    wire pv = mode==PV;
    wire rolling_input = sm || pv;
    wire multihead = dot || rolling_input;
    wire [5:0] slabs = multihead ? {rows,3'b000} : {3'b000,rows};
    wire ff = mode==GATE || mode==UP;
    wire [4:0] ntiles = mode==Q ? 8 : ff ? 16 :
                          (mode==K || mode==V || mode==PV) ? 1 : 4;
    wire [2:0] chunks = mode==DOWN ? 4 : mode==O ? 2 : 1;
    // All supported widths and tile counts are powers of two. Decode once
    // before bounds checking, keeping multipliers off the DMA launch path.
    reg [4:0] weights;
    reg [11:0] windows;
    reg [13:0] ia_beats;
    wire [11:0] window_count = dot ? {2'b0,slabs,4'b0} :
        mode==DOWN ? {1'b0,rows,8'b0} :
        mode==O ? {2'b0,rows,7'b0} : {slabs,6'b0};
    always @(posedge clk) if (state==DECODE) begin
        weights <= sm ? 0 : dot ? 1 : mode==DOWN ? 16 : mode==O ? 8 : ntiles;
        windows <= window_count;
        ia_beats <= {window_count,1'b0} + {3'b0,window_count[11:1]};
    end
    // All four 256x256 K^T tiles share one 128 KiB B bank.
    wire [13:0] tile_beats = 2048;
    wire [10:0] local_count = sm ? 160 : pv ? 64 : windows[10:0];
    assign local_ready = LOCAL_IA && state==LOAD_A && !rst;
    wire local_fire = local_ready && local_valid;
    wire [32:0] aend = {1'b0,abase} + ia_beats * 64;
    wire [32:0] wend = {1'b0,wbase} + weights * 131072;
    // Fixed addresses in 160-byte windows. Inputs and outputs can share
    // regions across commands, never within the same command.
    wire [10:0] src = mode==O ? 1024 : mode==DOWN ? 320 : mode==PV ? 640 : 0;
    wire [10:0] dst = mode==O ? 0 : mode==DOWN ? 1728 : probability ? 640 :
                       ff ? 320 : 1024;
    wire invalid = mode>PV || !rows || rows>5 ||
        (!LOCAL_IA && (|abase[5:0] || aend>33'h100000000)) || (!sm && (|wbase[5:0] || wend>33'h100000000));

    // Keep the MIG interface but physically disable write requests.
    assign awvalid = 1'b0;
    assign awaddr = 32'd0;
    assign awlen = 8'd0;
    assign wvalid = 1'b0;
    assign wlast = 1'b0;
    assign wdata = 512'd0;
    assign bready = 1'b0;

    // Only one IA transfer can exceed the DMA's 1024-window row counter.
    // Apply the fixed base *after* restoring the full window index.
    wire read_done, read_idle, read_fault;
    wire fault = read_fault || state==FAILED;
    wire prefetch = !sm && state>=WAIT_W && state<=NEXT_M &&
        fetch_id<weights && !fetching && read_idle &&
        (loaded==consumed || (!pv && loaded==consumed+1'b1));
    wire cross_start = 1'b0;
    wire ia = !LOCAL_IA && state==LOAD_A;
    wire load = !fault && (ia || prefetch || cross_start);
    // Advance the registered IA pointer on DMA completion. The reader
    // launch path only selects addresses, with no slab multiply or add.
    wire [31:0] read_base = cross_start ? hint_base : ia ? abase : next_w;
    wire [13:0] read_beats = !ia ? tile_beats : rolling_input ? 160 :
        second_a ? ia_beats-2560 : ia_beats>2560 ? 2560 : ia_beats;
    wire load_bank = ia ? second_a : (first_bank ^ loaded[0]);
    wire dma_score_valid;
    wire [511:0] dma_score_data;
    wire score_valid = LOCAL_IA ? (sm && local_fire) : dma_score_valid;
    wire [511:0] score_data = LOCAL_IA ? local_data[511:0] : dma_score_data;
    wire dma_awe, dma_abank, weight_we, weight_bank;
    wire [13:0] dma_addr;
    wire [11:0] weight_addr;
    wire [1279:0] dma_data;
    wire [1023:0] weight_data;
    wire [10:0] input_window = src + (LOCAL_IA ? local_index : {dma_abank,dma_addr[13:4]});
    // Stage the input address alongside its payload. WAIT_W (or the
    // next DMA request) leaves a full cycle for the final SRAM write.
    wire input_fire = LOCAL_IA ? (local_fire && !sm) : dma_awe;
    reg ia_we;
    reg [10:0] ia_window_q;
    reg [1279:0] ia_data_q;
    always @(posedge clk) begin
        ia_we <= !rst && input_fire;
        if (input_fire) begin
            ia_window_q <= input_window;
            ia_data_q <= LOCAL_IA ? local_data : dma_data;
        end
    end
    v31_read reader (
        .raw_mode(sm), .raw_data(dma_score_data), .raw_valid(dma_score_valid),
        .throttle(1'b0), .start(load), .stop_issue(fault), .base(read_base), .beats(read_beats),
        .bank(load_bank), .idle(read_idle), .done(read_done), .fault(read_fault),
        .act_we(dma_awe), .act_addr(dma_addr), .act_bank(dma_abank), .act_data(dma_data), .*
    );

    wire bypass_valid, bypass_ready, bypass_last;
    wire [3:0] bypass_row, sm_out_row;
    wire [1:0] bypass_group, sm_out_col_tile, sm_out_group, sm_out_sub;
    wire [511:0] bypass_int8_vec;
    wire [127:0] sm_out_int8_vec;
    wire [15:0] sm_out_mask;
    wire sm_out_valid, sm_done;
    wire pack_we, pack_done, pack_busy;
    wire [10:0] pack_addr;
    wire [1279:0] pack_data;
    assign bypass_ready = !pack_busy;
    wire tile_fire = bypass_valid && bypass_ready;
    wire [10:0] packed_base = dst + (m*ntiles+n)*16;
    // The scheduler can advance m/n as soon as the snapshot is accepted.
    // A single reservation protects the reorder scratch until SRAM commit.
    reg pending;
    reg [10:0] snapshot_dst;
    wire pack_start = (tile_fire && bypass_last) || (probability && sm_done);
    v5_reorder reorder (
        .clk(clk), .rst(rst), .sm_fire(sm_out_valid),
        .linear_fire(tile_fire),
        .start(pack_start), .probability(probability),
        .row(probability ? sm_out_row : bypass_row), .col(sm_out_col_tile),
        .grp(probability ? sm_out_group : bypass_group), .sub(sm_out_sub),
        .linear_data(bypass_int8_vec), .sm_data(sm_out_int8_vec), .mask(sm_out_mask),
        .base(probability ? dst : snapshot_dst), .busy(pack_busy), .done(pack_done),
        .we(pack_we), .addr(pack_addr), .data(pack_data)
    );

    // Register the next IA window before COMPUTE. QK keeps the same
    // sixteen windows across all four columns. PV reuses one input slab.
    reg [10:0] aindex;
    wire [10:0] row_stride = dot ? 11'd16 : pv ? 11'd0 : {2'b0,chunks,6'd0};
    wire [11:0] bindex = dot ? {2'b00,n[1:0],8'b0} : 12'd0;
    wire last_chunk = chunk+1==chunks;
    wire core_ready, drain_done;
    wire compute = state==COMPUTE;
    wire final_output = last_chunk && plane==3;
    wire drain = state==DRAIN && !(pending && final_output && !dot);
    always @(posedge clk) begin
        if (rst) pending <= 0;
        // Reserve the output scratch until probability writeback finishes.
        // QK can fill the opposite score bank throughout this interval.
        else if (state==NORMALIZE) pending <= 1;
        else if (drain && core_ready && final_output && !dot) begin
            snapshot_dst <= packed_base;
            pending <= 1;
        end else if (pack_done) pending <= 0;
    end
    v4_gemm_core #(.K_MAX(1024), .PLANE_W(12), .COL_TILES(4)) core (
        .clk(clk), .rst(rst),
        .act_we(ia_we || pack_we), .act_bank(pack_we ? pack_addr[10] : ia_window_q[10]),
        .act_addr({pack_we ? pack_addr[9:0] : ia_window_q[9:0],4'd0}),
        .act_data(pack_we ? pack_data : ia_data_q),
        .weight_we(weight_we), .weight_bank(weight_bank),
        .weight_addr(weight_addr), .weight_data(weight_data),
        .compute(compute), .compute_bank({(first_bank ^ consumed[0]),aindex[10],bindex,aindex[9:0]}),
        .digit_plane(plane), .k_last(dot ? 10'd255 : 10'd1023), .skip_enable(skip),
        .drain(drain), .drain_m(multihead ? 3'd0 : m[2:0]), .drain_plane(plane),
        .drain_first_accum(chunk==0 && plane==0),
        .drain_final_plane(last_chunk && plane==3),
        .drain_pot_shift(shift),
        .drain_col_tile(dot ? n[1:0] : 2'd0), .drain_softmax_en(dot),
        .score_valid(score_valid), .score_addr(score_addr), .score_data(score_data),
        .cfg_softmax_len(len), .softmax_start(state==NORMALIZE),
        .cmd_ready(core_ready), .drain_done(drain_done),
        .bypass_valid(bypass_valid), .bypass_ready(bypass_ready),
        .bypass_row(bypass_row), .bypass_group(bypass_group),
        .bypass_int8_vec(bypass_int8_vec), .bypass_last(bypass_last),
        .sm_out_valid(sm_out_valid), .sm_out_ready(1'b1),
        .sm_out_row(sm_out_row), .sm_out_col_tile(sm_out_col_tile),
        .sm_out_group(sm_out_group), .sm_out_sub(sm_out_sub),
        .sm_out_mask(sm_out_mask), .sm_out_int8_vec(sm_out_int8_vec), .sm_done(sm_done),
        .compute_done(), .accum_done(), .issue_valid(), .bypass_col_tile(), .sm_out_last()
    );

    wire progress = local_fire || (arvalid && arready) || (rvalid && rready) ||
        (compute && core_ready) || drain_done || sm_out_valid || pack_we;
    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            fetching <= 0;
            cached <= 0;
            hint_inflight <= 0;
            hint_enable <= 0;
            watchdog <= 0;
        end else begin
            watchdog <= (!busy || progress) ? 0 : watchdog+1'b1;
            if (cross_start) begin
                hint_enable <= 0;
                hint_inflight <= 1;
                cached_base <= hint_base;
                cached_bank <= load_bank;
            end
            if (hint_inflight && read_done) begin
                hint_inflight <= 0;
                cached <= 1;
            end
            if (prefetch) fetching <= 1;
            if (fetching && read_done) begin
                fetching <= 0;
                loaded <= loaded+1'b1;
                if (fetch_m+1==slabs) begin
                    next_w <= next_w+131072;
                    fetch_id <= fetch_id+1'b1;
                    fetch_m <= 0;
                end else fetch_m <= fetch_m+1'b1;
            end
            if (score_valid) score_addr <= score_addr+1'b1;
            case (state)
                IDLE: if (cmd_valid) begin
                    mode <= cmd_mode;
                    rows <= cmd_m;
                    len <= cmd_len;
                    skip <= cmd_skip;
                    shift <= cmd_mode==QK ? cmd_qshift :
                             cmd_mode==PV ? cmd_vshift : cmd_shift;
                    abase <= cmd_a;
                    wbase <= cmd_w;
                    hint_base <= {cmd_y[31:6],6'd0};
                    hint_enable <= cmd_y[5:0]==6'd1 && cmd_y[31:6]<=26'h3fff800;
                    state <= DECODE;
                end
                DECODE: state <= CHECK;
                CHECK: state <= invalid ? REJECT : LAUNCH;
                LAUNCH: begin
                    aindex <= src;
                    local_index <= 0;
                    score_addr <= 0;
                    m <= 0;
                    n <= 0;
                    chunk <= 0;
                    plane <= 0;
                    second_a <= 0;
                    loaded <= cache_hit ? 1 : 0;
                    first_bank <= cache_hit && cached_bank;
                    cached <= 0;
                    weight_id <= 0;
                    consumed <= 0;
                    fetch_m <= 0;
                    fetch_id <= 0;
                    next_w <= wbase + (cache_hit ? 131072 : 0);
                    state <= LOAD_A;
                end
                LOAD_A: if (!LOCAL_IA) state <= WAIT_A;
                else if (local_fire) begin
                    if (local_index+1==local_count) begin
                        local_index <= 0;
                        delay_q <= 6;
                        state <= sm ? MAX_WAIT : WAIT_W;
                    end else local_index <= local_index+1'b1;
                end
                WAIT_A: if (read_done) begin
                    if (rolling_input) abase <= abase + 32'd10240;
                    else if (windows>1024 && !second_a) abase <= abase + 32'd163840;
                    if (sm) begin
                        delay_q <= 6; // drain V3 max tree
                        state <= MAX_WAIT;
                    end else if (!rolling_input && windows>1024 && !second_a) begin
                        second_a <= 1;
                        state <= LOAD_A;
                    end else state <= WAIT_W;
                end
                WAIT_W: if (loaded>consumed) state <= COMPUTE;
                COMPUTE: if (core_ready) state <= DRAIN;
                DRAIN: if (drain && core_ready) begin
                    plane <= plane+1'b1;
                    if (plane!=3) state <= COMPUTE;
                    else if (dot && n==3) state <= QK_TAIL;
                    // A rolling PV refill shares the write port with reorder.
                    // For other GEMMs, overlap drain and pack with next compute.
                    else state <= pv ? WAIT_PACK : NEXT_M;
                end
                // Match V4.1: wait for the fourth drain, requant, input register and row max.
                QK_TAIL: if (drain_done) begin
                    delay_q <= 6;
                    state <= MAX_WAIT;
                end
                MAX_WAIT: if (delay_q!=0) delay_q <= delay_q-1'b1;
                          else if (!pending) state <= NORMALIZE;
                NORMALIZE: state <= dot ? NEXT_M : WAIT_SM;
                WAIT_SM: if (sm_done) state <= WAIT_PACK;
                COMMIT: if (!pending && !hint_inflight && !cross_start) state <= SUCCESS;
                WAIT_PACK: if (pack_done) state <= NEXT_M;
                // Softmax streams one 10-row slab at a time. GEMMs reload
                // each weight tile for every M block, then advance K and N.
                NEXT_M: if (dot && n!=3) begin
                    // Finish all 1024 scores before recycling the 10-row slab.
                    n <= n+1'b1;
                    state <= COMPUTE;
                end else if (m+1<slabs) begin
                    if (dot) n <= 0;
                    score_addr <= 0;
                    m <= m+1'b1;
                    aindex <= aindex + row_stride;
                    consumed <= consumed+1'b1;
                    state <= rolling_input ? LOAD_A : WAIT_W;
                end else if (sm || weight_id+1==weights) state <= COMMIT;
                else begin
                    m <= 0;
                    weight_id <= weight_id+1'b1;
                    consumed <= consumed+1'b1;
                    chunk <= last_chunk ? 0 : chunk+1'b1;
                    aindex <= last_chunk ? src : src + {3'd0,chunk,6'd0} + 11'd64;
                    if (last_chunk) n <= n+1'b1;
                    state <= WAIT_W;
                end
                REJECT: begin
                    cached <= 0;
                    state <= IDLE;
                end
                SUCCESS: state <= IDLE;
                default: state <= FAILED;
            endcase
            if (fault || (busy && &watchdog && !progress)) state <= FAILED;
        end
    end
endmodule
