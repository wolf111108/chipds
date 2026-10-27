class v2_host_driver extends uvm_driver #(v2_host_item);
  `uvm_component_utils(v2_host_driver)
  virtual sim_v2_system_if vif;
  v2_system_cfg cfg;
  bit force_out_stall,force_status_stall;
  function new(string name,uvm_component parent);super.new(name,parent);endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if(!uvm_config_db#(virtual sim_v2_system_if)::get(this,"","vif",vif))
      `uvm_fatal("NO_VIF","system interface not configured")
    if(!uvm_config_db#(v2_system_cfg)::get(this,"","cfg",cfg))
      `uvm_fatal("NO_CFG","system config not configured")
  endfunction
  task sink_readies();
    int stalls[3];
    bit r[3];
    foreach(stalls[i]) stalls[i]=0;
    forever begin
      @(negedge vif.clk);
      for(int i=0;i<3;i++) begin
        if(vif.rst) begin r[i]=0;stalls[i]=0;end
        else if(stalls[i]>=cfg.sink_stall_max) begin r[i]=1;stalls[i]=0;end
        else begin
          r[i]=($urandom_range(0,99)>=cfg.sink_stall_percent);
          if(r[i]) stalls[i]=0;else stalls[i]++;
        end
      end
      vif.load_rsp_ready=r[0];vif.out_ready=force_out_stall ? 0 : r[1];vif.status_ready=force_status_stall ? 0 : r[2];
    end
  endtask
  task reset_dut(input int unsigned cycles);
    @(negedge vif.clk);vif.rst=1;vif.load_valid=0;vif.cmd_valid=0;
    repeat(cycles<1 ? 1 : cycles) @(vif.sample_cb);
    @(negedge vif.clk);vif.rst=0;force_out_stall=0;force_status_stall=0;
  endtask
  task send_load(input bit [161:0] payload);
    bit accepted,returned;
    accepted=0;returned=0;
    @(negedge vif.clk);vif.load_payload=payload;vif.load_valid=1;
    for(int i=0;i<cfg.timeout_cycles;i++) begin
      @(vif.sample_cb);
      if(vif.sample_cb.rst) `uvm_fatal("UNEXPECTED_RESET","reset while sending load")
      if(vif.sample_cb.load_ready===1'b1) begin
        accepted=1;
        returned=(vif.sample_cb.load_rsp_valid===1'b1 && vif.sample_cb.load_rsp_ready===1'b1);
        break;
      end
    end
    if(!accepted) `uvm_fatal("LOAD_TIMEOUT","DUT never accepted host load; RTL implementation required")
    @(negedge vif.clk);vif.load_valid=0;
    if(!returned) begin
      for(int i=0;i<cfg.timeout_cycles;i++) begin
        @(vif.sample_cb);
        if(vif.sample_cb.load_rsp_valid===1'b1 && vif.sample_cb.load_rsp_ready===1'b1) begin returned=1;break;end
      end
      if(!returned) `uvm_fatal("LOAD_RSP_TIMEOUT","accepted load has no completion")
    end
  endtask
  task send_cmd(input bit [127:0] payload,input bit wait_completion);
    bit accepted,completed;
    accepted=0;completed=0;
    @(negedge vif.clk);vif.cmd_payload=payload;vif.cmd_valid=1;
    for(int i=0;i<cfg.timeout_cycles;i++) begin
      @(vif.sample_cb);
      if(vif.sample_cb.cmd_ready===1'b1) begin accepted=1;break;end
    end
    if(!accepted) `uvm_fatal("CMD_TIMEOUT","DUT never accepted command")
    @(negedge vif.clk);vif.cmd_valid=0;
    if(wait_completion) begin
      for(int i=0;i<cfg.timeout_cycles;i++) begin
        @(vif.sample_cb);
        if(vif.sample_cb.status_valid===1'b1 && vif.sample_cb.status_ready===1'b1) begin completed=1;break;end
      end
      if(!completed) `uvm_fatal("JOB_TIMEOUT","accepted job did not produce accepted status")
    end
  endtask
  task race_load_cmd(input bit [161:0] load_payload,input bit [127:0] command);
    bit load_accepted,cmd_accepted,complete;
    load_accepted=0;cmd_accepted=0;complete=0;
    @(negedge vif.clk);vif.load_payload=load_payload;vif.cmd_payload=command;
    vif.load_valid=1;vif.cmd_valid=1;
    for(int i=0;i<cfg.timeout_cycles;i++) begin
      @(vif.sample_cb);
      if(vif.sample_cb.load_valid && vif.sample_cb.load_ready) load_accepted=1;
      if(vif.sample_cb.cmd_valid && vif.sample_cb.cmd_ready) cmd_accepted=1;
      @(negedge vif.clk);
      if(load_accepted) vif.load_valid=0;
      if(cmd_accepted) begin vif.cmd_valid=0;break;end
    end
    if(!load_accepted || !cmd_accepted) `uvm_fatal("ARBITRATION_TIMEOUT","load/cmd race failed to make progress")
    for(int i=0;i<cfg.timeout_cycles;i++) begin
      @(vif.sample_cb);
      if(vif.sample_cb.status_valid && vif.sample_cb.status_ready) begin complete=1;break;end
    end
    if(!complete) `uvm_fatal("ARBITRATION_JOB_TIMEOUT","race command failed to complete")
  endtask
  task reset_at_sink(input bit [127:0] command,input bit at_status);
    bit observed;
    observed=0;
    if(at_status) force_status_stall=1;else force_out_stall=1;
    send_cmd(command,0);
    for(int i=0;i<cfg.timeout_cycles;i++) begin
      @(vif.sample_cb);
      if((at_status && vif.sample_cb.status_valid) || (!at_status && vif.sample_cb.out_valid)) begin observed=1;break;end
    end
    if(!observed) `uvm_fatal("RESET_POINT_TIMEOUT","requested reset checkpoint was never reached")
    // Hold the output/status for several cycles before synchronous cancellation.
    repeat(5) @(vif.sample_cb);
    reset_dut(2);
  endtask
  task run_phase(uvm_phase phase);
    fork
      sink_readies();
      begin
        v2_host_item item;
        forever begin
          seq_item_port.get_next_item(item);
          case(item.operation)
            V2_RESET: reset_dut(item.cycles);
            V2_LOAD: send_load(item.load_payload);
            V2_CMD: send_cmd(item.cmd_payload,1);
            V2_CMD_ONLY: send_cmd(item.cmd_payload,0);
            V2_LOAD_CMD_RACE: race_load_cmd(item.load_payload,item.cmd_payload);
            V2_CMD_RESET_OUT: reset_at_sink(item.cmd_payload,0);
            V2_CMD_RESET_STATUS: reset_at_sink(item.cmd_payload,1);
            V2_IDLE: repeat(item.cycles) @(vif.sample_cb);
            default: `uvm_fatal("BAD_HOST_OP","unsupported host transaction")
          endcase
          seq_item_port.item_done();
          if(cfg.source_gap_max>0) repeat($urandom_range(0,cfg.source_gap_max)) @(vif.sample_cb);
        end
      end
    join
  endtask
endclass

class v2_system_monitor extends uvm_monitor;
  `uvm_component_utils(v2_system_monitor)
  virtual sim_v2_system_if vif;
  uvm_analysis_port #(v2_cycle) ap;
  function new(string name,uvm_component parent);super.new(name,parent);ap=new("ap",this);endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if(!uvm_config_db#(virtual sim_v2_system_if)::get(this,"","vif",vif))
      `uvm_fatal("NO_VIF","system interface not configured")
  endfunction
  task run_phase(uvm_phase phase);
    longint unsigned cycle=0;
    v2_cycle sample;
    forever begin
      @(vif.sample_cb);
      sample=v2_cycle::type_id::create("sample");sample.cycle=cycle++;
      sample.rst=vif.sample_cb.rst;
      sample.load_valid=vif.sample_cb.load_valid;sample.load_ready=vif.sample_cb.load_ready;
      sample.load_payload=vif.sample_cb.load_payload;
      sample.load_rsp_valid=vif.sample_cb.load_rsp_valid;sample.load_rsp_ready=vif.sample_cb.load_rsp_ready;
      sample.load_rsp_payload=vif.sample_cb.load_rsp_payload;
      sample.cmd_valid=vif.sample_cb.cmd_valid;sample.cmd_ready=vif.sample_cb.cmd_ready;
      sample.cmd_payload=vif.sample_cb.cmd_payload;
      sample.out_valid=vif.sample_cb.out_valid;sample.out_ready=vif.sample_cb.out_ready;
      sample.out_payload=vif.sample_cb.out_payload;
      sample.status_valid=vif.sample_cb.status_valid;sample.status_ready=vif.sample_cb.status_ready;
      sample.status_payload=vif.sample_cb.status_payload;sample.busy=vif.sample_cb.busy;
      ap.write(sample);
    end
  endtask
endclass

class v2_system_coverage extends uvm_subscriber #(v2_cycle);
  `uvm_component_utils(v2_system_coverage)
  int ab,wb,ob,m,n,k,code;
  bit legal_command;
  bit skip,saturated,zero_mac;
  covergroup jobs;
    option.per_instance=1;
    act_width: coverpoint ab {bins supported[]={4,6,8,10,12};}
    weight_width: coverpoint wb {bins supported[]={4,8};}
    out_width: coverpoint ob {bins supported[]={4,8};}
    rows: coverpoint m iff(legal_command) {bins supported[]={[1:`V2_P]};}
    channels: coverpoint n iff(legal_command) {bins supported[]={[1:`V2_C]};}
    depth: coverpoint k {bins boundary[]={1,15,16,17,767,768};bins middle={[2:14],[18:766]};}
    sparse_mode: coverpoint skip;
    numerical_modes: cross act_width,weight_width,out_width,sparse_mode;
  endgroup
  covergroup completions;
    option.per_instance=1;
    status_code: coverpoint code {bins codes[]={[0:4]};illegal_bins other=default;}
    zero_contribution: coverpoint zero_mac;
  endgroup
  covergroup outputs;
    option.per_instance=1;
    clipping: coverpoint saturated;
  endgroup
  function new(string name,uvm_component parent);
    super.new(name,parent);jobs=new;completions=new;outputs=new;
  endfunction
  function void write(v2_cycle t);
    if(t.rst) return;
    if(t.cmd_valid && t.cmd_ready) begin
      ab=t.cmd_payload[114:111];wb=t.cmd_payload[118:115];ob=t.cmd_payload[122:119];
      m=t.cmd_payload[91:88];n=t.cmd_payload[100:92];k=t.cmd_payload[110:101];skip=t.cmd_payload[123];
      legal_command=(m>=1 && m<=`V2_P && n>=1 && n<=`V2_C && k>=1 && k<=768
                     && ab inside {4,6,8,10,12} && wb inside {4,8} && ob inside {4,8});
      jobs.sample();
    end
    if(t.out_valid && t.out_ready) begin saturated=t.out_payload[90];outputs.sample();end
    if(t.status_valid && t.status_ready) begin
      code=t.status_payload[23:16];zero_mac=(t.status_payload[119:88]==0);completions.sample();
    end
  endfunction
endclass
