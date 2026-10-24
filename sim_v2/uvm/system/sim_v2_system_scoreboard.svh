class v2_system_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(v2_system_scoreboard)
  uvm_analysis_imp #(v2_cycle,v2_system_scoreboard) imp;
  v2_system_reference reference_model;
  v2_system_cfg cfg;
  v2_cycle previous;
  bit have_previous,active,status_seen;
  bit [25:0] expected_load_rsp[$];
  int unsigned accepted_jobs,completed_jobs,cancelled_jobs,matched_outputs,matched_loads;
  int unsigned output_count;
  longint unsigned busy_cycles,stall_cycles;
  bit [279:0] frozen_status;
  function new(string name,uvm_component parent);super.new(name,parent);imp=new("imp",this);endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);reference_model=v2_system_reference::type_id::create("reference_model");
    if(!uvm_config_db#(v2_system_cfg)::get(this,"","cfg",cfg)) `uvm_fatal("NO_CFG","scoreboard cfg")
  endfunction
  function void check_holds(v2_cycle t);
    if(!have_previous || previous.rst || t.rst) return;
    if(previous.load_valid && !previous.load_ready &&
       (t.load_valid!==1'b1 || t.load_payload!==previous.load_payload)) `uvm_error("LOAD_HOLD","host changed stalled load")
    if(previous.cmd_valid && !previous.cmd_ready &&
       (t.cmd_valid!==1'b1 || t.cmd_payload!==previous.cmd_payload)) `uvm_error("CMD_HOLD","host changed stalled command")
    if(previous.load_rsp_valid && !previous.load_rsp_ready &&
       (t.load_rsp_valid!==1'b1 || t.load_rsp_payload!==previous.load_rsp_payload)) `uvm_error("LOAD_RSP_HOLD","DUT changed stalled load response")
    if(previous.out_valid && !previous.out_ready &&
       (t.out_valid!==1'b1 || t.out_payload!==previous.out_payload)) `uvm_error("OUT_HOLD","DUT changed stalled result")
    if(previous.status_valid && !previous.status_ready &&
       (t.status_valid!==1'b1 || t.status_payload!==previous.status_payload)) `uvm_error("STATUS_HOLD","DUT changed stalled status")
  endfunction
  function void inspect_status(v2_cycle t);
    bit [279:0] expected;
    expected='0;expected[15:0]=reference_model.job[23:8];expected[23:16]=reference_model.expected_code;
    expected[87:24]=busy_cycles;expected[119:88]=reference_model.issued_packs;
    expected[151:120]=reference_model.issued_packs;expected[183:152]=reference_model.skipped_packs;
    expected[215:184]=output_count;expected[279:216]=stall_cycles;
    if(reference_model.expected_outputs.size()!=0)
      `uvm_error("EARLY_STATUS",$sformatf("status published with %0d missing outputs",reference_model.expected_outputs.size()))
    if(t.status_payload!==expected)
      `uvm_error("STATUS_MISMATCH",$sformatf("cycle=%0d expected=%070h observed=%070h busy=%0d stalls=%0d issued=%0d skipped=%0d outputs=%0d",t.cycle,expected,t.status_payload,busy_cycles,stall_cycles,reference_model.issued_packs,reference_model.skipped_packs,output_count))
  endfunction
  function void write(v2_cycle t);
    bit [25:0] expected_rsp,actual_expected_rsp;
    bit [90:0] expected_out;
    int unsigned load_code;
    check_holds(t);
    if(t.rst===1'b1) begin
      if(active) cancelled_jobs++;
      active=0;status_seen=0;expected_load_rsp.delete();reference_model.invalidate();
      output_count=0;busy_cycles=0;stall_cycles=0;
      // Synchronous reset: outputs must be quiet after a reset edge, not necessarily before its first edge.
      if(have_previous && previous.rst &&
         (t.out_valid!==1'b0 || t.status_valid!==1'b0 || t.load_rsp_valid!==1'b0 || t.busy!==1'b0))
        `uvm_error("RESET_LEAK","DUT valid or busy persisted after reset edge")
      previous=t;have_previous=1;return;
    end
    if($isunknown({t.rst,t.load_ready,t.load_rsp_valid,t.cmd_ready,t.out_valid,t.status_valid,t.busy}))
      `uvm_error("UNKNOWN_CONTROL",$sformatf("unknown control at cycle %0d",t.cycle))
    if(t.load_rsp_valid && $isunknown(t.load_rsp_payload)) `uvm_error("UNKNOWN_LOAD_RSP","X in valid response")
    if(t.out_valid && $isunknown(t.out_payload)) `uvm_error("UNKNOWN_OUT","X in valid output")
    if(t.status_valid && $isunknown(t.status_payload)) `uvm_error("UNKNOWN_STATUS","X in valid status")
    if(!active && (t.out_valid || t.status_valid))
      `uvm_error("RESULT_BEFORE_CMD","result/status visible before a previously accepted command")
    if(active) begin
      if(t.busy!==1'b1) `uvm_error("BUSY_DROPPED","busy must hold through status acceptance")
      if(t.load_ready!==1'b0 || t.cmd_ready!==1'b0) `uvm_error("JOB_ISOLATION","load/cmd admitted during active job")
      if(!status_seen && !t.status_valid) busy_cycles++;
      if(t.out_valid && !t.out_ready && !status_seen) stall_cycles++;
    end else if(t.busy===1'b1) `uvm_error("BUSY_WITHOUT_JOB","busy without an accepted active command")
    if(t.load_valid && t.cmd_ready) `uvm_error("LOAD_PRIORITY","cmd_ready asserted while load_valid")
    if(expected_load_rsp.size()!=0 && t.cmd_ready) `uvm_error("LOAD_DRAIN","cmd_ready before all load responses were consumed")
    if(t.status_valid && !status_seen && reference_model.expected_outputs.size()!=0)
      `uvm_error("EARLY_STATUS_VALID","status became valid before final output accepting edge")
    // A previous load response can retire on the same edge as a new load request.
    if(t.load_valid && t.load_ready) begin
      if(active) `uvm_error("ACTIVE_LOAD","load accepted during job")
      if($isunknown(t.load_payload)) `uvm_fatal("HOST_X","unknown accepted host load")
      load_code=reference_model.load(t.load_payload);
      expected_rsp='0;expected_rsp[17:0]=t.load_payload[17:0];expected_rsp[25:18]=load_code;
      expected_load_rsp.push_back(expected_rsp);
    end
    if(t.load_rsp_valid && expected_load_rsp.size()==0)
      `uvm_error("UNSOLICITED_LOAD_RSP","load response valid without outstanding request")
    if(t.load_rsp_valid && t.load_rsp_ready) begin
      if(expected_load_rsp.size()==0) `uvm_error("EXTRA_LOAD_RSP","load completion without request")
      else begin
        actual_expected_rsp=expected_load_rsp.pop_front();
        if(t.load_rsp_payload!==actual_expected_rsp)
          `uvm_error("LOAD_RSP_MISMATCH",$sformatf("expected=%h observed=%h",actual_expected_rsp,t.load_rsp_payload))
        matched_loads++;
      end
    end
    if(expected_load_rsp.size()>1) `uvm_error("LOAD_CAPACITY","more than one unconsumed load response")
    if(t.cmd_valid && t.cmd_ready) begin
      if(active || expected_load_rsp.size()!=0 || t.load_valid)
        `uvm_fatal("BAD_CMD_ACCEPT","command accepted before IDLE/image writes complete")
      if($isunknown(t.cmd_payload)) `uvm_fatal("HOST_X","unknown accepted command")
      reference_model.predict(t.cmd_payload);active=1;status_seen=0;
      output_count=0;busy_cycles=0;stall_cycles=0;accepted_jobs++;
    end
    if(t.out_valid && (!active || reference_model.expected_code!=0 || status_seen))
      `uvm_error("UNEXPECTED_RESULT_VALID","result visible outside successful active job")
    if(t.out_valid && t.out_ready) begin
      if(reference_model.expected_outputs.size()==0) `uvm_error("EXTRA_RESULT","duplicate/unexpected output")
      else begin
        expected_out=reference_model.expected_outputs.pop_front();
        if(t.out_payload!==expected_out)
          `uvm_error("RESULT_MISMATCH",$sformatf("cycle=%0d ordinal=%0d expected=%023h actual=%023h",t.cycle,output_count,expected_out,t.out_payload))
        matched_outputs++;output_count++;
      end
    end
    if(t.status_valid) begin
      if(!active) `uvm_error("EXTRA_STATUS","status visible without active command")
      else if(!status_seen) begin inspect_status(t);frozen_status=t.status_payload;status_seen=1;end
      else if(t.status_payload!==frozen_status) `uvm_error("STATUS_FROZEN","status counters changed under backpressure")
      if(t.status_ready && active) begin completed_jobs++;active=0;status_seen=0;end
    end
    previous=t;have_previous=1;
  endfunction
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if(active || expected_load_rsp.size()!=0 || reference_model.expected_outputs.size()!=0)
      `uvm_error("OUTSTANDING",$sformatf("active=%0d load_rsp=%0d outputs=%0d",active,expected_load_rsp.size(),reference_model.expected_outputs.size()))
    if(completed_jobs<cfg.min_completed_jobs || cancelled_jobs<cfg.min_cancelled_jobs)
      `uvm_error("VACUOUS",$sformatf("completed=%0d required=%0d cancelled=%0d required=%0d",completed_jobs,cfg.min_completed_jobs,cancelled_jobs,cfg.min_cancelled_jobs))
    if(accepted_jobs!=completed_jobs+cancelled_jobs) `uvm_error("CONSERVATION","accepted != completed + reset_cancelled")
  endfunction
  function void report_phase(uvm_phase phase);
    `uvm_info("V2_COUNTS",$sformatf("accepted_jobs=%0d completed_jobs=%0d cancelled_jobs=%0d matched_outputs=%0d matched_loads=%0d outstanding=%0d",accepted_jobs,completed_jobs,cancelled_jobs,matched_outputs,matched_loads,int'(active)+expected_load_rsp.size()+reference_model.expected_outputs.size()),UVM_LOW)
  endfunction
endclass

class v2_system_env extends uvm_env;
  `uvm_component_utils(v2_system_env)
  v2_host_driver driver;
  v2_host_sequencer sequencer;
  v2_system_monitor monitor;
  v2_system_scoreboard scoreboard;
  v2_system_coverage coverage;
  function new(string name,uvm_component parent);super.new(name,parent);endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    driver=v2_host_driver::type_id::create("driver",this);
    sequencer=v2_host_sequencer::type_id::create("sequencer",this);
    monitor=v2_system_monitor::type_id::create("monitor",this);
    scoreboard=v2_system_scoreboard::type_id::create("scoreboard",this);
    coverage=v2_system_coverage::type_id::create("coverage",this);
  endfunction
  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);driver.seq_item_port.connect(sequencer.seq_item_export);
    monitor.ap.connect(scoreboard.imp);monitor.ap.connect(coverage.analysis_export);
  endfunction
endclass
