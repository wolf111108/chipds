// =====================================================================
// job_controller -- one-job lifecycle, configuration checks and accounting
// Spec: docs/spec_v2/{02_PROTOCOLS,03_MODULES,04_STATES_TIMING}.md, M01.
// Input closure, retirement, last output and status are separate milestones.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"

module job_controller (
    input  wire                       clk,
    input  wire                       rst,
    input  wire                       cmd_valid,
    output wire                       cmd_ready,
    input  wire [`V2_CMD_W-1:0]        cmd_payload,
    output wire                       status_valid,
    input  wire                       status_ready,
    output wire [`V2_STATUS_W-1:0]     status_payload,
    input  wire                       load_valid,
    input  wire                       load_idle,
    output wire                       load_enable,
    output wire                       busy,
    input  wire [64*`V2_C-1:0]         qtable,
    output wire [`V2_CMD_W-1:0]        context_o,
    output wire                       start,
    output wire                       run_enable,
    output wire                       mac_enable,
    output wire                       emit_enable,
    input  wire                       tile_issued_valid,
    input  wire [26:0]                tile_issued_payload,
    input  wire                       issue_fire,
    input  wire                       mac_retire,
    input  wire                       join_empty,
    input  wire                       pipe_empty,
    input  wire                       frontend_idle,
    input  wire                       out_fire,
    input  wire                       out_last,
    input  wire                       out_stall
);
    localparam [2:0] S_IDLE   = 3'd0;
    localparam [2:0] S_CHECK  = 3'd1;
    localparam [2:0] S_START  = 3'd2;
    localparam [2:0] S_RUN    = 3'd3;
    localparam [2:0] S_DRAIN  = 3'd4;
    localparam [2:0] S_EMIT   = 3'd5;
    localparam [2:0] S_STATUS = 3'd6;

    localparam [7:0] CODE_OK        = 8'd0;
    localparam [7:0] CODE_VERSION   = 8'd1;
    localparam [7:0] CODE_SHAPE     = 8'd2;
    localparam [7:0] CODE_MODE      = 8'd3;
    localparam [7:0] CODE_QPARAM    = 8'd4;
    localparam [3:0] TOKEN_LIMIT   = `V2_P;
    localparam [8:0] CHANNEL_LIMIT = `V2_C;
    localparam [9:0] K_LIMIT       = `V2_K_MAX;

    reg [2:0]                  state_q, state_d;
    reg [`V2_CMD_W-1:0]        context_q;
    reg [`V2_STATUS_W-1:0]     status_payload_q;
    reg [7:0]                  check_channel_q, check_channel_d;
    reg                        input_closed_q, input_closed_d;
    reg [3:0]                  pending_count_q, pending_count_d;
    reg [63:0]                 busy_cycles_q, busy_cycles_d;
    reg [31:0]                 issued_packs_q, issued_packs_d;
    reg [31:0]                 retired_packs_q, retired_packs_d;
    reg [31:0]                 skipped_packs_q, skipped_packs_d;
    reg [31:0]                 output_count_q, output_count_d;
    reg [63:0]                 output_stall_cycles_q, output_stall_cycles_d;
    reg                        create_status;
    reg [7:0]                  status_code;
    reg [7:0]                  basic_error_code;

    wire [15:0] job_id      = context_q[23:8];
    wire [31:0] m_base      = context_q[55:24];
    wire [31:0] n_base      = context_q[87:56];
    wire [3:0]  m_count     = context_q[91:88];
    wire [8:0]  n_count     = context_q[100:92];
    wire [9:0]  k_count     = context_q[110:101];
    wire [3:0]  act_bits    = context_q[114:111];
    wire [3:0]  weight_bits = context_q[118:115];
    wire [3:0]  out_bits    = context_q[122:119];

    // 33-bit arithmetic exposes coordinate wrap instead of truncating it.
    wire [32:0] last_m_index = {1'b0, m_base} + {29'd0, m_count} - 33'd1;
    wire [32:0] last_n_index = {1'b0, n_base} + {24'd0, n_count} - 33'd1;
    wire [63:0] check_qparam = qtable[64*check_channel_q +: 64];
    wire signed [6:0] check_exp = $signed(check_qparam[38:32]);
    wire check_qparam_bad = (check_qparam[63:39] != 25'd0)
                         || (check_exp < -7'sd31) || (check_exp > 7'sd31);
    wire check_last_channel = ({1'b0, check_channel_q} + 9'd1 == n_count);

    wire [4:0] tile_edn           = tile_issued_payload[20:16];
    wire [4:0] tile_k_valid_count = tile_issued_payload[25:21];
    wire       tile_final         = tile_issued_payload[26];
    wire       cmd_fire           = cmd_valid && cmd_ready;
    wire       status_fire        = status_valid && status_ready;

    assign context_o      = context_q;
    assign status_payload = status_payload_q;
    assign cmd_ready      = !rst && (state_q == S_IDLE) && load_idle && !load_valid;
    assign status_valid   = !rst && (state_q == S_STATUS);
    assign load_enable    = !rst && (state_q == S_IDLE);
    assign busy           = !rst && (state_q != S_IDLE);
    assign start          = !rst && (state_q == S_START);
    assign run_enable     = !rst && (state_q == S_RUN);
    assign mac_enable     = !rst && ((state_q == S_RUN) || (state_q == S_DRAIN));
    assign emit_enable    = !rst && (state_q == S_EMIT);

    // Host-visible error priority: version/reserved, shape/coordinates, modes,
    // then one active QPARAM per CHECK cycle.
    always @(*) begin
        basic_error_code = CODE_OK;
        if ((context_q[7:0] != 8'd1) || (context_q[127:124] != 4'd0))
            basic_error_code = CODE_VERSION;
        else if ((m_count == 4'd0) || (m_count > TOKEN_LIMIT)
              || (n_count == 9'd0) || (n_count > CHANNEL_LIMIT)
              || (k_count == 10'd0) || (k_count > K_LIMIT)
              || last_m_index[32] || last_n_index[32])
            basic_error_code = CODE_SHAPE;
        else if (!((act_bits == 4'd4) || (act_bits == 4'd6)
                || (act_bits == 4'd8) || (act_bits == 4'd10) || (act_bits == 4'd12))
              || !((weight_bits == 4'd4) || (weight_bits == 4'd8))
              || !((out_bits == 4'd4) || (out_bits == 4'd8)))
            basic_error_code = CODE_MODE;
    end

    always @(*) begin
        state_d               = state_q;
        check_channel_d       = check_channel_q;
        input_closed_d        = input_closed_q;
        pending_count_d       = pending_count_q;
        busy_cycles_d         = busy_cycles_q;
        issued_packs_d        = issued_packs_q;
        retired_packs_d       = retired_packs_q;
        skipped_packs_d       = skipped_packs_q;
        output_count_d        = output_count_q;
        output_stall_cycles_d = output_stall_cycles_q;
        create_status         = 1'b0;
        status_code           = CODE_OK;

        // Exclude the command acceptance edge and STATUS backpressure.
        if ((state_q != S_IDLE) && (state_q != S_STATUS))
            busy_cycles_d = busy_cycles_q + 64'd1;

        if ((state_q == S_RUN) || (state_q == S_DRAIN)) begin
            if (issue_fire)
                issued_packs_d = issued_packs_q + 32'd1;
            if (mac_retire)
                retired_packs_d = retired_packs_q + 32'd1;
            case ({issue_fire, mac_retire})
                2'b10: pending_count_d = pending_count_q + 4'd1;
                2'b01: pending_count_d = pending_count_q - 4'd1;
                default: pending_count_d = pending_count_q;
            endcase
            if (tile_issued_valid) begin
                skipped_packs_d = skipped_packs_q
                               + {27'd0, tile_k_valid_count} - {27'd0, tile_edn};
                if (tile_final)
                    input_closed_d = 1'b1;
            end
        end
        if (state_q == S_EMIT) begin
            if (out_fire)
                output_count_d = output_count_q + 32'd1;
            if (out_stall)
                output_stall_cycles_d = output_stall_cycles_q + 64'd1;
        end

        case (state_q)
            S_IDLE: begin
                if (cmd_fire) begin
                    state_d               = S_CHECK;
                    check_channel_d       = 8'd0;
                    input_closed_d        = 1'b0;
                    pending_count_d       = 4'd0;
                    busy_cycles_d         = 64'd0;
                    issued_packs_d        = 32'd0;
                    retired_packs_d       = 32'd0;
                    skipped_packs_d       = 32'd0;
                    output_count_d        = 32'd0;
                    output_stall_cycles_d = 64'd0;
                end
            end
            S_CHECK: begin
                if (basic_error_code != CODE_OK) begin
                    status_code   = basic_error_code;
                    create_status = 1'b1;
                    state_d       = S_STATUS;
                end else if (check_qparam_bad) begin
                    status_code   = CODE_QPARAM;
                    create_status = 1'b1;
                    state_d       = S_STATUS;
                end else if (check_last_channel)
                    state_d = S_START;
                else
                    check_channel_d = check_channel_q + 8'd1;
            end
            S_START: begin
                pending_count_d = 4'd0;
                input_closed_d  = 1'b0;
                state_d         = S_RUN;
            end
            S_RUN: begin
                if (tile_issued_valid && tile_final)
                    state_d = S_DRAIN;
            end
            S_DRAIN: begin
                // Registered closure and occupancy are observed after retirement.
                // There is deliberately no RUN-to-EMIT shortcut.
                if (input_closed_q && (pending_count_q == 4'd0)
                    && join_empty && pipe_empty && frontend_idle)
                    state_d = S_EMIT;
            end
            S_EMIT: begin
                if (out_fire && out_last) begin
                    create_status = 1'b1;
                    state_d       = S_STATUS;
                end
            end
            S_STATUS: begin
                if (status_fire)
                    state_d = S_IDLE;
            end
            default: state_d = S_IDLE;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            state_q               <= S_IDLE;
            context_q             <= {`V2_CMD_W{1'b0}};
            status_payload_q      <= {`V2_STATUS_W{1'b0}};
            check_channel_q       <= 8'd0;
            input_closed_q        <= 1'b0;
            pending_count_q       <= 4'd0;
            busy_cycles_q         <= 64'd0;
            issued_packs_q        <= 32'd0;
            retired_packs_q       <= 32'd0;
            skipped_packs_q       <= 32'd0;
            output_count_q        <= 32'd0;
            output_stall_cycles_q <= 64'd0;
        end else begin
            state_q               <= state_d;
            check_channel_q       <= check_channel_d;
            input_closed_q        <= input_closed_d;
            pending_count_q       <= pending_count_d;
            busy_cycles_q         <= busy_cycles_d;
            issued_packs_q        <= issued_packs_d;
            retired_packs_q       <= retired_packs_d;
            skipped_packs_q       <= skipped_packs_d;
            output_count_q        <= output_count_d;
            output_stall_cycles_q <= output_stall_cycles_d;
            if (cmd_fire)
                context_q <= cmd_payload;
            // Next counters include the last out_fire and completion cycle.
            // Nothing rewrites this register while status_valid is stalled.
            if (create_status)
                status_payload_q <= {output_stall_cycles_d, output_count_d,
                                     skipped_packs_d, retired_packs_d,
                                     issued_packs_d, busy_cycles_d,
                                     status_code, job_id};
        end
    end

    // synthesis translate_off
    wire [31:0] expected_outputs = {28'd0, m_count} * {23'd0, n_count};
    always @(posedge clk) begin
        if (!rst) begin
            if (cmd_fire && (^cmd_payload === 1'bx))
                $fatal(1, "job_controller: unknown command field");
            if ((state_q == S_CHECK) && (basic_error_code == CODE_OK)
                && (^check_qparam === 1'bx))
                $fatal(1, "job_controller: active QPARAM was not initialized");
            if (issue_fire && (state_q != S_RUN))
                $fatal(1, "job_controller: issue outside RUN");
            if (mac_retire && !mac_enable)
                $fatal(1, "job_controller: retirement outside RUN/DRAIN");
            if (mac_retire && (pending_count_q == 4'd0))
                $fatal(1, "job_controller: retirement without a pending pack");
            if (pending_count_d > 4'd7)
                $fatal(1, "job_controller: pending exceeds join plus pipe capacity");
            if (tile_issued_valid && ((state_q != S_RUN) || input_closed_q
                || (tile_edn > tile_k_valid_count) || (tile_k_valid_count > 5'd16)))
                $fatal(1, "job_controller: invalid tile closure event");
            if (out_fire && !emit_enable)
                $fatal(1, "job_controller: output acceptance outside EMIT");
            if (out_fire && (out_last != (output_count_d == expected_outputs)))
                $fatal(1, "job_controller: last/output count mismatch");
            if (create_status && (status_code == CODE_OK)
                && ((issued_packs_d != retired_packs_d)
                    || (output_count_d != expected_outputs)))
                $fatal(1, "job_controller: success with incomplete accounting");
        end
    end
    // synthesis translate_on
endmodule

`default_nettype wire
