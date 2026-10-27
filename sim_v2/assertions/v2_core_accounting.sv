// Independent interface accounting: no DUT occupancy/FSM registers are read.
// See contracts.json verification_requirements V2-OWN/DRAIN/CTX/EVT.
`timescale 1ns/1ps
`include "config_v2.vh"
module v2_core_accounting (
    input wire clk, rst, start,
    input wire [`V2_CMD_W-1:0] context_i,
    input wire [64*`V2_C-1:0] qtable,
    input wire cmd_fire, status_fire,
    input wire act_req_fire, act_rsp_fire,
    input wire w_req_fire, w_rsp_fire,
    input wire issue_fire, mac_fire, mac_retire,
    input wire desc_fire, tile_closed, final_tile, release_valid,
    input wire emit_enable
);
    integer act_pending = 0;
    integer weight_pending = 0;
    integer joined = 0;
    integer inflight = 0;
    integer descriptors = 0;
    bit closed = 0;
    bit active = 0;
    bit snapshot = 0;
    logic [`V2_CMD_W-1:0] held_context;
    logic [64*`V2_C-1:0] held_qtable;
    always @(posedge clk) begin
        if (rst) begin
            act_pending = 0;
            weight_pending = 0;
            joined = 0;
            inflight = 0;
            descriptors = 0;
            closed = 0;
            active = 0;
            snapshot = 0;
        end else begin
            if (active) begin
                if (!snapshot) begin
                    held_context = context_i;
                    held_qtable = qtable;
                    snapshot = 1;
                end else begin
                    if (context_i !== held_context)
                        $fatal(1, "%m: CTX_CHANGED during job");
                    for (int c=0; c<`V2_C; c++)
                        if (c < held_context[100:92] &&
                            qtable[64*c+:64] !== held_qtable[64*c+:64])
                            $fatal(1, "%m: QPARAM_CHANGED channel=%0d", c);
                end
            end
            if (cmd_fire) begin active = 1; snapshot = 0; end
            if (status_fire) begin active = 0; snapshot = 0; end
            if (start) begin
                if (act_pending != 0 || weight_pending != 0 || joined != 0 || inflight != 0 || descriptors != 0)
                    $fatal(1, "%m: START with outstanding prior transactions");
                closed = 0;
            end
            // Check pre-edge ownership: same-edge arrivals cannot legitimize
            // an unsolicited return, retirement, or tile close.
            if (act_rsp_fire && act_pending == 0)
                $fatal(1, "%m: ACT_UNSOLICITED");
            if (w_rsp_fire && weight_pending == 0)
                $fatal(1, "%m: WEIGHT_UNSOLICITED");
            if (mac_fire && joined == 0)
                $fatal(1, "%m: MAC_WITHOUT_ISSUE");
            if (mac_retire && inflight == 0)
                $fatal(1, "%m: RETIRE_WITHOUT_MAC");
            if (tile_closed && descriptors == 0)
                $fatal(1, "%m: CLOSE_WITHOUT_DESCRIPTOR");
            if (issue_fire !== w_req_fire)
                $fatal(1, "%m: NONATOMIC_ISSUE");
            if (release_valid !== tile_closed)
                $fatal(1, "%m: CLOSE_RELEASE_MISMATCH");
            if (closed && (issue_fire || desc_fire || tile_closed))
                $fatal(1, "%m: WORK_AFTER_FINAL_CLOSE");
            if (emit_enable && (!closed || act_pending != 0 || weight_pending != 0 ||
                                joined != 0 || inflight != 0 || descriptors != 0))
                $fatal(1, "%m: EMIT_BEFORE_DRAIN");
            act_pending += int'(act_req_fire) - int'(act_rsp_fire);
            weight_pending += int'(w_req_fire) - int'(w_rsp_fire);
            joined += int'(issue_fire) - int'(mac_fire);
            inflight += int'(mac_fire) - int'(mac_retire);
            descriptors += int'(desc_fire) - int'(tile_closed);
            if (tile_closed && final_tile) closed = 1;
            if (act_pending < 0 || act_pending > 2 ||
                weight_pending < 0 || weight_pending > 4 ||
                joined < 0 || joined > 4 || inflight < 0 || inflight > 3 ||
                descriptors < 0 || descriptors > 1)
                $fatal(1, "%m: CREDIT_BOUND act=%0d weight=%0d join=%0d pipe=%0d desc=%0d",
                       act_pending, weight_pending, joined, inflight, descriptors);
        end
    end
endmodule
