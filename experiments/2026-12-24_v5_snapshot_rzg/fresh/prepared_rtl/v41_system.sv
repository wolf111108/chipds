// D3 job controller + AXI master. Addresses are byte addresses.
// A group owns one resident W set and 'reuse' independent IA/output blocks.
module v41_system #(parameter integer TIMEOUT_BITS=24) (
    input wire clk, rst,
    input wire cmd_valid,
    output wire cmd_ready,
    input wire [31:0] cmd_w, cmd_a, cmd_y,
    input wire [9:0] cmd_k,
    input wire [4:0] cmd_chunks, cmd_shift,
    input wire [7:0] cmd_groups, cmd_reuse,
    input wire [10:0] cmd_len,
    input wire cmd_qk, cmd_skip,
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
    localparam IDLE=0, SHAPE=1, STRIDES=2, RANGES=3, CHECK=4, LAUNCH=5,
               WAIT_INPUT=6, COMPUTE=7, DRAIN=8, QK_TAIL=9, MAX_WAIT=10,
               NEXT_TILE=11, WAIT_B=12, SUCCESS=13, REJECT=14, FAILED=15,
               COUNT_BEATS=16, SPANS=17;
    reg [4:0] state;
    assign cmd_ready = !rst && state == IDLE;
    assign busy = state != IDLE && state != SUCCESS && state != REJECT && state != FAILED;
    assign done = state == SUCCESS;
    assign error = state == REJECT || state == FAILED;

    reg [31:0] wptr, aptr, yptr;
    reg [9:0] k;
    reg [4:0] chunks, shift;
    reg [7:0] groups, reuse;
    reg [10:0] sm_len;
    reg qk, skip;
    reg [15:0] tiles;
    reg [14:0] rows;
    reg [5:0] windows;
    reg [16:0] wrows;
    reg [10:0] awindows;
    reg [13:0] wbeats, abeats;
    reg [24:0] total_wrows;
    reg [29:0] total_abeats;
    reg [23:0] ybeats;
    reg [33:0] wend, yend;
    reg [36:0] aend;
    // Controller counts completed loads; never wrap into a still-live half.
    reg [15:0] tile, a_loaded;
    reg [7:0] grp, used, w_loaded;
    reg loading, load_a;
    wire read_done, read_idle, read_fault, write_fault, write_done, throttle;
    wire need_a = a_loaded < tiles && a_loaded <= tile + 1'b1;
    wire need_w = w_loaded < groups && w_loaded <= grp + 1'b1;
    wire choose_a = need_a && (a_loaded == tile || !need_w || w_loaded > grp);
    wire launch = state == LAUNCH;
    wire bus_fault = read_fault || write_fault || state == FAILED;
    wire load = state >= WAIT_INPUT && state <= NEXT_TILE &&
                !loading && read_idle && (need_a || need_w) && !bus_fault;
    wire act_we, weight_we, act_bank, weight_bank;
    wire [13:0] act_addr;
    wire [11:0] weight_addr;
    wire [1279:0] act_data;
    wire [1023:0] weight_data;
    v31_read reader (
        .clk(clk),.rst(rst),.start(load),.stop_issue(bus_fault),.throttle(throttle),
        .base(choose_a ? aptr : wptr),.beats(choose_a ? abeats : wbeats),
        .ia(choose_a),.bank(choose_a ? a_loaded[0] : w_loaded[0]),
        .idle(read_idle),.done(read_done),.fault(read_fault),
        .act_we(act_we),.act_addr(act_addr),.act_bank(act_bank),.act_data(act_data),
        .weight_we(weight_we),.weight_addr(weight_addr),.weight_bank(weight_bank),
        .weight_data(weight_data),
        .araddr(araddr),
        .arlen(arlen),
        .arvalid(arvalid),
        .arready(arready),
        .rdata(rdata),
        .rlast(rlast),
        .rvalid(rvalid),
        .rresp(rresp),
        .rid(rid),
        .rready(rready)
    );
    wire bypass_valid, bypass_ready, sm_out_valid, sm_out_ready;
    wire [511:0] bypass_int8_vec;
    wire [127:0] sm_out_int8_vec;
    wire [15:0] sm_out_mask;
    v31_write writer (
        .clk(clk),.rst(rst),.start(launch),.stop_issue(bus_fault),.qk(qk),
        .base(yptr),.beats(ybeats),.idle(),.done(write_done),
        .fault(write_fault),.throttle(throttle),
        .bypass_valid(bypass_valid),.bypass_ready(bypass_ready),
        .bypass_int8_vec(bypass_int8_vec),.sm_out_valid(sm_out_valid),
        .sm_out_ready(sm_out_ready),.sm_out_int8_vec(sm_out_int8_vec),
        .sm_out_mask(sm_out_mask),
        .awaddr(awaddr),
        .awlen(awlen),
        .awvalid(awvalid),
        .awready(awready),
        .wdata(wdata),
        .wvalid(wvalid),
        .wlast(wlast),
        .wready(wready),
        .bvalid(bvalid),
        .bresp(bresp),
        .bid(bid),
        .bready(bready)
    );

    reg [1:0] plane, col;
    reg [4:0] chunk;
    reg [11:0] wbase;
    reg [9:0] abase;
    reg sm_busy;
    reg [2:0] tail_wait;
    wire core_ready, drain_done, sm_done;
    wire final_chunk = chunk == chunks - 1'b1;
    wire final_plane = plane == 3 && final_chunk;
    wire softmax_start = state == MAX_WAIT && tail_wait == 0 && !sm_busy;
    wire compute = state == COMPUTE;
    wire drain = state == DRAIN;
    // Keep the V3.1 DMA schedule. Each K chunk must fit the signed V4 plane.
    v4_gemm_core #(.PLANE_W(12)) core (
        .clk(clk),.rst(rst),.act_we(act_we),.act_bank(act_bank),
        .act_addr(act_addr),.act_data(act_data),.weight_we(weight_we),
        .weight_bank(weight_bank),.weight_addr(weight_addr),.weight_data(weight_data),
        .compute(compute),.compute_bank({grp[0],tile[0],wbase,abase}),
        .digit_plane(plane),.k_last(k-1'b1),.skip_enable(skip),
        .drain(drain),.drain_plane(plane),.drain_first_accum(!chunk && !plane),
        .drain_final_plane(final_plane),.drain_pot_shift(shift),
        .drain_col_tile(col),.drain_softmax_en(qk),
        .cfg_softmax_len(sm_len),.softmax_start(softmax_start),
        .cmd_ready(core_ready),.drain_done(drain_done),
        .compute_done(),.issue_valid(),.accum_done(),
        .bypass_last(),.bypass_col_tile(),.bypass_group(),.bypass_row(),
        .sm_out_last(),.sm_out_row(),.sm_out_col_tile(),.sm_out_group(),.sm_out_sub(),
        .bypass_valid(bypass_valid),.bypass_ready(bypass_ready),
        .bypass_int8_vec(bypass_int8_vec),.sm_out_valid(sm_out_valid),
        .sm_out_ready(sm_out_ready),.sm_out_int8_vec(sm_out_int8_vec),
        .sm_out_mask(sm_out_mask),.sm_done(sm_done)
    );

    // Fail closed on a bus error or lost progress. Keep outstanding AXI
    // offers stable; only a coordinated master + slave reset permits restart.
    reg [TIMEOUT_BITS-1:0] watchdog;
    wire progress = (arvalid && arready) || (rvalid && rready) ||
                    (awvalid && awready) || (wvalid && wready) ||
                    (bvalid && bready) || (compute && core_ready) || drain_done || sm_done;
    reg writes_complete;
    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            loading <= 0;
            sm_busy <= 0;
            watchdog <= 0;
            writes_complete <= 0;
        end else begin
            if (!busy || progress) watchdog <= 0;
            else watchdog <= watchdog + 1'b1;
            if (write_done) writes_complete <= 1;
            if (sm_done) sm_busy <= 0;
            if (load) begin
                loading <= 1;
                load_a <= choose_a;
            end
            if (read_done) begin
                loading <= 0;
                if (load_a) begin
                    a_loaded <= a_loaded + 1'b1;
                    aptr <= aptr + {abeats,6'b0};
                end else begin
                    w_loaded <= w_loaded + 1'b1;
                    wptr <= wptr + {wbeats,6'b0};
                end
            end
            case (state)
                IDLE: if (cmd_valid) begin
                    wptr <= cmd_w;
                    aptr <= cmd_a;
                    yptr <= cmd_y;
                    k <= cmd_k;
                    chunks <= cmd_chunks;
                    groups <= cmd_groups;
                    reuse <= cmd_reuse;
                    qk <= cmd_qk;
                    sm_len <= cmd_len;
                    skip <= cmd_skip;
                    shift <= cmd_shift;
                    state <= SHAPE;
                end
                SHAPE: begin
                    tiles <= groups * reuse;
                    rows <= k * chunks;
                    windows <= (k + 11'd15) >> 4;
                    state <= STRIDES;
                end
                STRIDES: begin
                    wrows <= qk ? {rows,2'b0} : rows;
                    awindows <= chunks * windows;
                    ybeats <= tiles * (qk ? 24'd160 : 24'd40);
                    state <= COUNT_BEATS;
                end
                // Isolate the beat rounding, DSP products and byte-address
                // adders. Only the descriptor prologue pays these cycles.
                COUNT_BEATS: begin
                    wbeats <= wrows << 1;
                    abeats <= (awindows * 5 + 1) >> 1;
                    state <= SPANS;
                end
                SPANS: begin
                    total_wrows <= wrows * groups;
                    total_abeats <= abeats * tiles;
                    state <= RANGES;
                end
                RANGES: begin
                    wend <= {2'b0,wptr} + {total_wrows,7'b0};
                    aend <= {5'b0,aptr} + {total_abeats,6'b0};
                    yend <= {2'b0,yptr} + {ybeats,6'b0};
                    state <= CHECK;
                end
                CHECK: begin
                    if (k == 0 || k > 768 || !chunks || !tiles ||
                        wrows > 4096 || awindows > 1024 ||
                        (qk && (sm_len == 0 || sm_len > 1024)) ||
                        |{wptr[5:0],aptr[5:0],yptr[5:0]} ||
                        wend > 34'h100000000 || aend > 37'h100000000 ||
                        yend > 34'h100000000 ||
                        (yptr < wend && wptr < yend) || (yptr < aend && aptr < yend))
                        state <= REJECT;
                    else state <= LAUNCH;
                end
                LAUNCH: begin
                    tile <= 0;
                    grp <= 0;
                    used <= 0;
                    a_loaded <= 0;
                    w_loaded <= 0;
                    writes_complete <= 0;
                    state <= WAIT_INPUT;
                end
                WAIT_INPUT: if (a_loaded > tile && w_loaded > grp) begin
                    chunk <= 0;
                    plane <= 0;
                    col <= 0;
                    wbase <= 0;
                    abase <= 0;
                    state <= COMPUTE;
                end
                COMPUTE: if (core_ready) state <= DRAIN;
                // Core stalls drain acceptance until compute and any older
                // snapshot have completed. Next compute may overlap this drain.
                DRAIN: if (core_ready) begin
                    plane <= plane + 1'b1;
                    state <= COMPUTE;
                    if (plane == 3) begin
                        wbase <= wbase + k;
                        if (!final_chunk) begin
                            chunk <= chunk + 1'b1;
                            abase <= abase + windows;
                        end else begin
                            chunk <= 0;
                            abase <= 0;
                            if (!qk) state <= NEXT_TILE;
                            else if (col == 3) state <= QK_TAIL;
                            else col <= col + 1'b1;
                        end
                    end
                end
                // In a QK-only job wr_bank != rd_bank whenever SM is busy.
                // Thus after last drain acceptance the final INT8 write and
                // two row-max stages advance without any downstream stalls.
                QK_TAIL: if (drain_done) begin
                    tail_wait <= 5;
                    state <= MAX_WAIT;
                end
                MAX_WAIT: begin
                    if (tail_wait != 0) tail_wait <= tail_wait - 1'b1;
                    if (softmax_start) begin
                        sm_busy <= 1;
                        state <= NEXT_TILE;
                    end
                end
                NEXT_TILE: begin
                    tile <= tile + 1'b1;
                    if (used + 1'b1 == reuse) begin
                        used <= 0;
                        grp <= grp + 1'b1;
                    end else used <= used + 1'b1;
                    state <= tile + 1'b1 == tiles ? WAIT_B : WAIT_INPUT;
                end
                WAIT_B: if (writes_complete && !sm_busy) state <= SUCCESS;
                SUCCESS, REJECT: state <= IDLE;
                default: state <= FAILED;
            endcase
            if (bus_fault || &watchdog) state <= FAILED;
        end
    end
endmodule
