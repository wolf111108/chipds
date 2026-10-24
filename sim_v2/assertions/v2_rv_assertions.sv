// Optional bind/instance checker for any v2 ready/valid producer.
// It observes public interfaces only and does not constrain the receiver.
module v2_rv_assertions #(parameter int WIDTH=1, parameter bit CHECK_RESET=0)
  (input logic clk, rst, valid, ready, input logic [WIDTH-1:0] payload);
  property held_until_accepted;
    @(posedge clk) disable iff(rst)
      valid && !ready |=> valid && $stable(payload);
  endproperty
  a_hold: assert property(held_until_accepted)
    else $fatal(1,"ready/valid producer dropped or changed a blocked item");
  a_known_control: assert property(@(posedge clk) disable iff(rst)
      !$isunknown({valid,ready})) else $fatal(1,"X/Z on ready/valid");
  a_known_payload: assert property(@(posedge clk) disable iff(rst)
      valid |-> !$isunknown(payload)) else $fatal(1,"X/Z on valid payload");
  generate if (CHECK_RESET) begin
    a_reset: assert property(@(posedge clk) rst |-> !valid)
      else $fatal(1,"producer valid during reset");
  end endgenerate
endmodule

