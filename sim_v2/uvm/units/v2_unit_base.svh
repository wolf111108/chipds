// Shared UVM lifecycle. A checker must observe real data before declaring success.
class v2_unit_base extends uvm_test;
  `uvm_component_utils(v2_unit_base)
  virtual v2_units_if vif;
  int unsigned checks;
  function new(string name="v2_unit_base",uvm_component parent=null); super.new(name,parent); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if(!uvm_config_db#(virtual v2_units_if)::get(this,"","vif",vif))
      `uvm_fatal("NO_VIF","v2_units_if was not configured")
  endfunction
  function void expect_true(bit ok,string why);
    checks++;
    if(!ok) `uvm_fatal("UNIT_MISMATCH",why)
  endfunction
  function void report_phase(uvm_phase phase);
    uvm_report_server server; server=uvm_report_server::get_server();
    if(checks>0 && server.get_severity_count(UVM_ERROR)==0 && server.get_severity_count(UVM_FATAL)==0)
      `uvm_info("SIM_V2_UVM_PASS",$sformatf("test=%s checked=%0d",get_type_name(),checks),UVM_NONE)
  endfunction
  task clocks(int n=1); repeat(n) begin @(posedge vif.clk); #1ps; end endtask
  task reset_dut();
    @(negedge vif.clk); vif.rst=1; clocks(4);
    @(negedge vif.clk); vif.rst=0; clocks(1);
  endtask
  virtual task exercise(); `uvm_fatal("ABSTRACT","Select a concrete v2_<module>_test") endtask
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    reset_dut();
    fork
      begin exercise(); end
      begin clocks(20000); `uvm_fatal("UNIT_TIMEOUT","DUT did not complete; an RTL skeleton is not a pass") end
    join_any
    disable fork;
    if(checks==0) `uvm_fatal("VACUOUS_PASS","No DUT comparisons were performed")
    `uvm_info("UNIT_PASS",$sformatf("%s: %0d DUT checks",get_type_name(),checks),UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass

// Caller keeps response ready low while waiting, so a response cannot be lost.
`define V2_WAIT(SIG, LABEL) \
  begin \
    int wait_count; wait_count=0; \
    while((SIG)!==1'b1) begin \
      @(negedge vif.clk); wait_count++; \
      if(wait_count>=128) `uvm_fatal("NO_PROGRESS",LABEL) \
    end \
  end

// Source payload/valid are held until a sampled rising-edge handshake.
`define V2_SEND(V, R, PAYLOAD, DATA) \
  begin \
    int wait_count; bit accepted; wait_count=0; accepted=0; \
    @(negedge vif.clk); PAYLOAD=DATA; V=1; \
    while(!accepted) begin \
      @(posedge vif.clk); accepted=((R)===1'b1 && !vif.rst); wait_count++; \
      if(wait_count>=128) `uvm_fatal("NO_PROGRESS",`"R did not accept source request`") \
    end \
    @(negedge vif.clk); V=0; \
  end
