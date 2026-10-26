// =====================================================================
// bsc_accel_v2 -- single-clock BSC / DSP packing / PoT accelerator
// Spec: docs/spec_v2/03_MODULES.md M00.
// This module only connects the documented channels; job_controller owns
// the job lifecycle. All packed fields follow the LSB-first protocol.
// =====================================================================
`timescale 1ns/1ps
`default_nettype none
`include "config_v2.vh"

module bsc_accel_v2 (
    input  wire                       clk,
    input  wire                       rst,

    input  wire                       load_valid,
    output wire                       load_ready,
    input  wire [`V2_LOAD_W_TOTAL-1:0] load_payload,
    output wire                       load_rsp_valid,
    input  wire                       load_rsp_ready,
    output wire [`V2_LOAD_RSP_W-1:0]  load_rsp_payload,

    input  wire                       cmd_valid,
    output wire                       cmd_ready,
    input  wire [`V2_CMD_W-1:0]        cmd_payload,
    output wire                       out_valid,
    input  wire                       out_ready,
    output wire [`V2_OUT_W-1:0]        out_payload,
    output wire                       status_valid,
    input  wire                       status_ready,
    output wire [`V2_STATUS_W-1:0]     status_payload,
    output wire                       busy
);
    // Job control and the locked, read-only parameter table.
    wire                          load_enable, load_idle;
    wire [`V2_CMD_W-1:0]           job_context;
    wire                          start, run_enable, mac_enable, emit_enable;
    wire [64*`V2_C-1:0]           qtable;

    // Activation request/response, independently buffered by operand_store.
    wire                          act_req_valid, act_req_ready;
    wire [`V2_TILE_META_W-1:0]     act_req_payload;
    wire                          act_rsp_valid, act_rsp_ready;
    wire [`V2_ACT_RSP_W-1:0]       act_rsp_payload;

    // BSC descriptors, active-bank lookup and explicit owner release.
    wire                          desc_valid, desc_ready;
    wire [`V2_DESC_W-1:0]          desc_payload;
    wire                          release_valid;
    wire [16:0]                   release_payload;
    wire                          lookup_bank;
    wire [3:0]                    lookup_k;
    wire [2*`V2_P-1:0]            lookup_bg;
    wire [`V2_P-1:0]              lookup_sign;
    wire                          frontend_idle;

    // Atomic issue/weight request and ordered join output.
    wire                          issue_valid, issue_ready, issue_fire;
    wire [`V2_ISSUE_W-1:0]         issue_payload;
    wire                          w_req_valid, w_req_ready;
    wire [`V2_W_REQ_W-1:0]         w_req_payload;
    wire                          w_rsp_valid, w_rsp_ready;
    wire [`V2_W_RSP_W-1:0]         w_rsp_payload;
    wire                          mac_valid, mac_ready;
    wire [`V2_MAC_W-1:0]           mac_payload;
    wire                          join_empty;

    // Closure and retirement are event channels, with no ready signal.
    wire                          tile_issued_valid;
    wire [26:0]                   tile_issued_payload;
    wire                          mac_retire_valid;
    wire [44:0]                   mac_retire_payload;
    wire                          pipe_empty;

    // Frozen results -> one-lane reader -> three-stage elastic quantizer.
    wire [`V2_P*`V2_C*32-1:0]     sum_tile;
    wire                          qin_valid, qin_ready, reader_empty;
    wire [`V2_QIN_W-1:0]           qin_payload;
    wire signed [7:0]             quantized_value;
    wire                          quantized_saturated;
    wire [81:0]                   quantized_meta;
    wire                          out_fire = !rst && out_valid && out_ready;
    wire                          out_stall = out_valid && !out_ready;

    job_controller u_job_controller (
        .clk                 (clk),
        .rst                 (rst),
        .cmd_valid           (cmd_valid),
        .cmd_ready           (cmd_ready),
        .cmd_payload         (cmd_payload),
        .status_valid        (status_valid),
        .status_ready        (status_ready),
        .status_payload      (status_payload),
        .load_valid          (load_valid),
        .load_idle           (load_idle),
        .load_enable         (load_enable),
        .busy                (busy),
        .qtable              (qtable),
        .context_o           (job_context),
        .start               (start),
        .run_enable          (run_enable),
        .mac_enable          (mac_enable),
        .emit_enable         (emit_enable),
        .tile_issued_valid   (tile_issued_valid),
        .tile_issued_payload (tile_issued_payload),
        .issue_fire          (issue_fire),
        .mac_retire          (mac_retire_valid),
        .join_empty          (join_empty),
        .pipe_empty          (pipe_empty),
        .frontend_idle       (frontend_idle),
        .out_fire            (out_fire),
        .out_last            (out_payload[81]),
        .out_stall           (out_stall)
    );

    operand_store u_operand_store (
        .clk             (clk),
        .rst             (rst),
        .load_valid      (load_valid),
        .load_ready      (load_ready),
        .load_payload    (load_payload),
        .load_rsp_valid  (load_rsp_valid),
        .load_rsp_ready  (load_rsp_ready),
        .load_rsp_payload(load_rsp_payload),
        .load_enable     (load_enable),
        .load_idle       (load_idle),
        .act_req_valid   (act_req_valid),
        .act_req_ready   (act_req_ready),
        .act_req_payload (act_req_payload),
        .act_rsp_valid   (act_rsp_valid),
        .act_rsp_ready   (act_rsp_ready),
        .act_rsp_payload (act_rsp_payload),
        .w_req_valid     (w_req_valid),
        .w_req_ready     (w_req_ready),
        .w_req_payload   (w_req_payload),
        .w_rsp_valid     (w_rsp_valid),
        .w_rsp_ready     (w_rsp_ready),
        .w_rsp_payload   (w_rsp_payload),
        .qtable          (qtable)
    );

    bsc_frontend u_bsc_frontend (
        .clk             (clk),
        .rst             (rst),
        .context_i       (job_context),
        .start           (start),
        .run_enable      (run_enable),
        .act_req_valid   (act_req_valid),
        .act_req_ready   (act_req_ready),
        .act_req_payload (act_req_payload),
        .act_rsp_valid   (act_rsp_valid),
        .act_rsp_ready   (act_rsp_ready),
        .act_rsp_payload (act_rsp_payload),
        .desc_valid      (desc_valid),
        .desc_ready      (desc_ready),
        .desc_payload    (desc_payload),
        .release_valid   (release_valid),
        .release_payload (release_payload),
        .lookup_bank     (lookup_bank),
        .lookup_k        (lookup_k),
        .lookup_bg       (lookup_bg),
        .lookup_sign     (lookup_sign),
        .frontend_idle   (frontend_idle)
    );

    sparse_issue u_sparse_issue (
        .clk                 (clk),
        .rst                 (rst),
        .start               (start),
        .run_enable          (run_enable),
        .desc_valid          (desc_valid),
        .desc_ready          (desc_ready),
        .desc_payload        (desc_payload),
        .lookup_bank         (lookup_bank),
        .lookup_k            (lookup_k),
        .lookup_bg           (lookup_bg),
        .lookup_sign         (lookup_sign),
        .issue_valid         (issue_valid),
        .issue_ready         (issue_ready),
        .issue_payload       (issue_payload),
        .release_valid       (release_valid),
        .release_payload     (release_payload),
        .tile_issued_valid   (tile_issued_valid),
        .tile_issued_payload (tile_issued_payload)
    );

    operand_join u_operand_join (
        .clk             (clk),
        .rst             (rst),
        .context_i       (job_context),
        .start           (start),
        .issue_valid     (issue_valid),
        .issue_ready     (issue_ready),
        .issue_payload   (issue_payload),
        .w_req_valid     (w_req_valid),
        .w_req_ready     (w_req_ready),
        .w_req_payload   (w_req_payload),
        .w_rsp_valid     (w_rsp_valid),
        .w_rsp_ready     (w_rsp_ready),
        .w_rsp_payload   (w_rsp_payload),
        .mac_valid       (mac_valid),
        .mac_ready       (mac_ready),
        .mac_payload     (mac_payload),
        .issue_fire      (issue_fire),
        .join_empty      (join_empty)
    );

    dsp_mac_array u_dsp_mac_array (
        .clk                (clk),
        .rst                (rst),
        .context_i          (job_context),
        .start              (start),
        .mac_enable         (mac_enable),
        .mac_valid          (mac_valid),
        .mac_ready          (mac_ready),
        .mac_payload        (mac_payload),
        .mac_retire_valid   (mac_retire_valid),
        .mac_retire_payload (mac_retire_payload),
        .pipe_empty         (pipe_empty),
        .sum_tile           (sum_tile)
    );

    result_reader u_result_reader (
        .clk          (clk),
        .rst          (rst),
        .context_i    (job_context),
        .start        (start),
        .emit_enable  (emit_enable),
        .sum_tile     (sum_tile),
        .qtable       (qtable),
        .qin_valid    (qin_valid),
        .qin_ready    (qin_ready),
        .qin_payload  (qin_payload),
        .reader_empty (reader_empty)
    );

    pot_quantizer u_pot_quantizer (
        .clk           (clk),
        .rst           (rst),
        .in_valid      (qin_valid),
        .in_ready      (qin_ready),
        .in_acc        ($signed(qin_payload[82 +: 32])),
        .in_bias       ($signed(qin_payload[114 +: 32])),
        .in_scale_exp  ($signed(qin_payload[146 +: 7])),
        .in_out_int4   (qin_payload[153]),
        .in_meta       (qin_payload[81:0]),
        .out_valid     (out_valid),
        .out_ready     (out_ready),
        .out_q         (quantized_value),
        .out_saturated (quantized_saturated),
        .out_meta      (quantized_meta)
    );
    assign out_payload = {quantized_saturated, quantized_value, quantized_meta};

    // synthesis translate_off
    initial begin
        if ((`V2_P < 2) || (`V2_P > 8) || ((`V2_P % 2) != 0))
            $fatal(1, "bsc_accel_v2: P must be even and in [2,8]");
        if ((`V2_C < 16) || (`V2_C > 256) || ((`V2_C % 16) != 0))
            $fatal(1, "bsc_accel_v2: C must be a multiple of 16 in [16,256]");
        if ((`V2_USE_DSP48E1 != 0) && (`V2_USE_DSP48E1 != 1))
            $fatal(1, "bsc_accel_v2: invalid DSP implementation selection");
    end
    always @(posedge clk) begin
        if (!rst) begin
            if (mac_retire_valid && (mac_retire_payload[15:0] != job_context[23:8]))
                $fatal(1, "bsc_accel_v2: retired pack belongs to another job");
            if (out_fire && out_payload[81] && !reader_empty)
                $fatal(1, "bsc_accel_v2: output ended before reader drained");
        end
    end
    // synthesis translate_on
endmodule

`default_nettype wire
