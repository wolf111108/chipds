class v2_system_base_test extends uvm_test;
  `uvm_component_utils(v2_system_base_test)
  v2_system_env env;
  v2_system_cfg cfg;
  string scenario="smoke";
  int unsigned random_jobs=8;
  function new(string name,uvm_component parent);super.new(name,parent);endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);cfg=v2_system_cfg::type_id::create("cfg");
    void'($value$plusargs("V2_TIMEOUT_CYCLES=%d",cfg.timeout_cycles));
    void'($value$plusargs("V2_NUM_JOBS=%d",random_jobs));
    if(cfg.timeout_cycles<1 || random_jobs<1) `uvm_fatal("BAD_TEST_CONFIG","timeouts/job count must be positive")
    case(scenario)
      "smoke": cfg.min_completed_jobs=4;
      "random": cfg.min_completed_jobs=random_jobs;
      "negative": cfg.min_completed_jobs=13;
      "reset": begin cfg.min_completed_jobs=1;cfg.min_cancelled_jobs=3;end
      "arbitration": cfg.min_completed_jobs=1;
      "modes": cfg.min_completed_jobs=40;
      "backpressure": begin cfg.min_completed_jobs=3;cfg.sink_stall_percent=85;cfg.sink_stall_max=31;cfg.source_gap_max=0;end
    endcase
    uvm_config_db#(v2_system_cfg)::set(this,"env.*","cfg",cfg);
    env=v2_system_env::type_id::create("env",this);
  endfunction
  task run_phase(uvm_phase phase);
    v2_system_sequence sequence_item;
    phase.raise_objection(this);
    sequence_item=v2_system_sequence::type_id::create("sequence_item");
    sequence_item.scenario=scenario;sequence_item.random_jobs=random_jobs;
    sequence_item.start(env.sequencer);
    phase.drop_objection(this);
  endtask
  function void report_phase(uvm_phase phase);
    uvm_report_server report_server;
    super.report_phase(phase);report_server=uvm_report_server::get_server();
    if(report_server.get_severity_count(UVM_ERROR)==0 && report_server.get_severity_count(UVM_FATAL)==0)
      `uvm_info("SIM_V2_UVM_PASS",$sformatf("test=%s accepted_jobs=%0d completed_jobs=%0d cancelled_jobs=%0d matched_outputs=%0d outstanding=0",get_type_name(),env.scoreboard.accepted_jobs,env.scoreboard.completed_jobs,env.scoreboard.cancelled_jobs,env.scoreboard.matched_outputs),UVM_NONE)
  endfunction
endclass

class v2_system_smoke_test extends v2_system_base_test;
  `uvm_component_utils(v2_system_smoke_test)
  function new(string name,uvm_component parent);super.new(name,parent);scenario="smoke";endfunction
endclass
class v2_system_random_test extends v2_system_base_test;
  `uvm_component_utils(v2_system_random_test)
  function new(string name,uvm_component parent);super.new(name,parent);scenario="random";endfunction
endclass
class v2_system_backpressure_test extends v2_system_base_test;
  `uvm_component_utils(v2_system_backpressure_test)
  function new(string name,uvm_component parent);super.new(name,parent);scenario="backpressure";endfunction
endclass
class v2_system_negative_test extends v2_system_base_test;
  `uvm_component_utils(v2_system_negative_test)
  function new(string name,uvm_component parent);super.new(name,parent);scenario="negative";endfunction
endclass
class v2_system_reset_test extends v2_system_base_test;
  `uvm_component_utils(v2_system_reset_test)
  function new(string name,uvm_component parent);super.new(name,parent);scenario="reset";endfunction
endclass

class v2_system_arbitration_test extends v2_system_base_test;
  `uvm_component_utils(v2_system_arbitration_test)
  function new(string name,uvm_component parent);super.new(name,parent);scenario="arbitration";endfunction
endclass
class v2_system_modes_test extends v2_system_base_test;
  `uvm_component_utils(v2_system_modes_test)
  function new(string name,uvm_component parent);super.new(name,parent);scenario="modes";endfunction
endclass

// This checks the oracle and image encoding only. It does not instantiate the UVM DUT environment.
class v2_system_model_selftest extends uvm_test;
  `uvm_component_utils(v2_system_model_selftest)
  function new(string name,uvm_component parent);super.new(name,parent);endfunction
  task run_phase(uvm_phase phase);
    v2_system_reference reference_model;
    v2_image_builder image;
    v2_quant_t q;
    int expected_ties[8]='{-4,-2,-2,0,0,2,2,4};
    int values[8]='{-7,-5,-3,-1,1,3,5,7};
    phase.raise_objection(this);
    for(int i=0;i<8;i++) begin
      q=v2_quantize(values[i],0,-1,8);
      if($signed(q.q)!=expected_ties[i] || q.saturated) `uvm_fatal("ORACLE_TIE","integer RNE selftest")
    end
    q=v2_quantize(64'sd2147483647,64'sd2147483647,31,8);
    if(q.q!=8'd127 || !q.saturated) `uvm_fatal("ORACLE_MAX","positive shift/saturation")
    q=v2_quantize(-64'sd2147483648,-64'sd2147483648,31,4);
    if(q.q!=8'hf8 || !q.saturated) `uvm_fatal("ORACLE_MIN","negative shift/saturation")
    reference_model=v2_system_reference::type_id::create("reference_model");
    image=v2_image_builder::type_id::create("image");image.build(42,1,2,2,8,8,8,1,5);
    foreach(image.words[address]) if(reference_model.load(image.load_payload(address))!=0)
      `uvm_fatal("ORACLE_IMAGE","valid image rejected")
    reference_model.predict(image.command);
    if(reference_model.expected_code!=0 || reference_model.expected_outputs.size()!=2 ||
       reference_model.expected_outputs[0][89:82]!=8'hfa || reference_model.expected_outputs[1][89:82]!=8'h08 ||
       reference_model.issued_packs!=2 || reference_model.skipped_packs!=6)
      `uvm_fatal("ORACLE_GEMM","independent known 1x2x2 dense calculation/image/BSC counters")
    `uvm_info("SIM_V2_MODEL_PASS","SV oracle selftest passed; this is not a DUT/RTL pass",UVM_NONE)
    phase.drop_objection(this);
  endtask
endclass
