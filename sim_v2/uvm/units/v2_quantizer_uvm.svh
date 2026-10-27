class v2_quant_item extends uvm_sequence_item;
  `uvm_object_utils(v2_quant_item)
  rand int signed acc,bias,exp;
  rand bit int4;
  rand bit [81:0] meta;
  rand int unsigned gap;
  constraint legal { exp inside {[-31:31]}; gap inside {[0:3]}; }
  function new(string name="v2_quant_item"); super.new(name); endfunction
endclass

class v2_quant_sequence extends uvm_sequence#(v2_quant_item);
  `uvm_object_utils(v2_quant_sequence)
  int count=512;
  function new(string name="v2_quant_sequence"); super.new(name); endfunction
  task body();
    v2_quant_item tr;
    int signed edge_values[20]='{0,1,-1,3,-3,5,-5,7,-7,15,-15,127,-128,255,-257,
                                32'sh7fffffff,32'sh80000000,32'sh7ffffffe,32'sh80000001,1025};
    // All exponents, both formats, and signed endpoints are directed before random traffic.
    for(int e=-31;e<=31;e++) for(int f=0;f<2;f++) begin
      tr=v2_quant_item::type_id::create("edge"); start_item(tr);
      tr.acc=edge_values[(e+31)%20]; tr.bias=(e%3==0)?tr.acc:0;
      tr.exp=e;tr.int4=f;tr.meta={18'h3ffff,32'(e+31),32'(f)};tr.gap=0;
      finish_item(tr);
    end
    for(int v=0;v<20;v++) for(int f=0;f<2;f++) begin
      tr=v2_quant_item::type_id::create("ties"); start_item(tr);
      tr.acc=edge_values[v];tr.bias=0;tr.exp=-1;tr.int4=f;tr.meta=v;tr.gap=0;
      finish_item(tr);
    end
    for(int i=0;i<count;i++) begin
      tr=v2_quant_item::type_id::create("random"); start_item(tr);
      if(!tr.randomize()) `uvm_fatal("RAND","quantizer item randomization failed")
      finish_item(tr);
    end
  endtask
endclass

class v2_quant_driver extends uvm_driver#(v2_quant_item);
  `uvm_component_utils(v2_quant_driver)
  virtual v2_units_if vif;
  function new(string name,uvm_component parent);super.new(name,parent);endfunction
  function void build_phase(uvm_phase phase);
    if(!uvm_config_db#(virtual v2_units_if)::get(this,"","vif",vif)) `uvm_fatal("NO_VIF","quant driver")
  endfunction
  task run_phase(uvm_phase phase);
    v2_quant_item tr;
    bit pending;int wait_count,gaps;
    pending=0;wait_count=0;gaps=0;
    forever begin
      @(negedge vif.clk);
      if(!pending)begin
        tr=null;seq_item_port.try_next_item(tr);
        if(tr!=null)begin pending=1;gaps=tr.gap;wait_count=0;end
      end
      if(pending && gaps==0)begin
        vif.quant_in_valid=1;vif.quant_in_acc=tr.acc;vif.quant_in_bias=tr.bias;
        vif.quant_in_scale_exp=tr.exp;vif.quant_in_out_int4=tr.int4;vif.quant_in_meta=tr.meta;
      end else begin
        vif.quant_in_valid=0;
        if(pending)gaps--;
      end
      @(posedge vif.clk);
      if(pending && vif.quant_in_valid)begin
        if(!vif.rst && vif.quant_in_ready===1'b1)begin seq_item_port.item_done();pending=0;end
        else begin
          wait_count++;
          if(wait_count>256)
            `uvm_fatal("Q_TIMEOUT","quantizer input permanently blocked")
        end
      end
    end
  endtask
endclass

class v2_quant_sample extends uvm_sequence_item;
  `uvm_object_utils(v2_quant_sample)
  bit reset_seen,in_fire,out_fire;
  logic in_valid,in_ready,out_valid,out_ready;
  logic [153:0] in_packet;
  logic [90:0] out_packet;
  longint unsigned cycle;
  function new(string name="v2_quant_sample");super.new(name);endfunction
endclass

class v2_quant_monitor extends uvm_monitor;
  `uvm_component_utils(v2_quant_monitor)
  virtual v2_units_if vif;
  uvm_analysis_port#(v2_quant_sample) ap;
  longint unsigned cycles;
  function new(string name,uvm_component parent);super.new(name,parent);endfunction
  function void build_phase(uvm_phase phase);
    ap=new("ap",this);
    if(!uvm_config_db#(virtual v2_units_if)::get(this,"","vif",vif)) `uvm_fatal("NO_VIF","quant monitor")
  endfunction
  task run_phase(uvm_phase phase);
    v2_quant_sample s;
    forever begin
      @(posedge vif.clk);
      s=v2_quant_sample::type_id::create("sample");s.cycle=cycles++;
      s.reset_seen=vif.rst;
      s.in_valid=vif.quant_in_valid;s.in_ready=vif.quant_in_ready;
      s.out_valid=vif.quant_out_valid;s.out_ready=vif.quant_out_ready;
      s.in_fire=!vif.rst && s.in_valid===1'b1 && s.in_ready===1'b1;
      s.out_fire=!vif.rst && s.out_valid===1'b1 && s.out_ready===1'b1;
      s.in_packet={vif.quant_in_out_int4,vif.quant_in_scale_exp,vif.quant_in_bias,vif.quant_in_acc,vif.quant_in_meta};
      s.out_packet={vif.quant_out_saturated,vif.quant_out_q,vif.quant_out_meta};
      ap.write(s);
    end
  endtask
endclass

class v2_quant_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(v2_quant_scoreboard)
  uvm_analysis_imp#(v2_quant_sample,v2_quant_scoreboard) imp;
  typedef struct { bit [90:0] packet; longint unsigned accepted_at; bit unstalled; } expected_t;
  expected_t pending[$];
  int unsigned accepted,matched,flushed,stalls,reset_count,ii1_inputs,ii1_outputs,exact_latency_checks;
  longint unsigned previous_in,previous_out;bit have_in,have_out;
  bit last_in_stall,last_out_stall;
  logic [153:0] held_in;
  logic [90:0] held_out;
  covergroup quant_cov with function sample(int exp,bit fmt,bit sign_acc,bit sat);
    option.per_instance=1;
    exponent:coverpoint exp {bins min={-31};bins right[]={[-30:-1]};bins zero={0};bins left[]={[1:30]};bins max={31};}
    format:coverpoint fmt;
    sign_cp:coverpoint sign_acc;
    saturation:coverpoint sat;
    format_sign:cross format,sign_cp;
  endgroup
  function new(string name,uvm_component parent);super.new(name,parent);quant_cov=new;endfunction
  function void build_phase(uvm_phase phase);imp=new("imp",this);endfunction
  function void write(v2_quant_sample s);
    expected_t e;quant_result_t q;
    int signed acc,bias,exp;
    if(s.reset_seen) begin
      flushed+=pending.size();pending.delete();last_in_stall=0;last_out_stall=0;have_in=0;have_out=0;reset_count++;return;
    end
    if($isunknown({s.in_ready,s.out_valid})) `uvm_fatal("Q_X","Unknown ready/valid after reset")
    if(last_in_stall && (s.in_valid!==1'b1 || s.in_packet!==held_in)) `uvm_fatal("Q_SOURCE_HOLD","input changed while stalled")
    if(last_out_stall && (s.out_valid!==1'b1 || s.out_packet!==held_out)) `uvm_fatal("Q_HOLD","output/meta changed while stalled")
    last_in_stall=s.in_valid===1'b1 && s.in_ready===1'b0;
    last_out_stall=s.out_valid===1'b1 && s.out_ready===1'b0;
    held_in=s.in_packet;held_out=s.out_packet;
    if(last_out_stall) stalls++;
    if(s.out_ready!==1'b1)foreach(pending[i])pending[i].unstalled=0;
    if(s.out_fire) begin
      if(pending.size()==0) `uvm_fatal("Q_UNEXPECTED","Output without an accepted input")
      e=pending.pop_front();
      if(s.cycle-e.accepted_at<3) `uvm_fatal("Q_LATENCY","Output retired before the three-stage contract")
      if(e.unstalled)begin
        if(s.cycle-e.accepted_at!=3)`uvm_fatal("Q_LATENCY","Unstalled quantizer latency must be exactly three cycles")
        exact_latency_checks++;
      end
      if(have_out && s.cycle==previous_out+1)ii1_outputs++;previous_out=s.cycle;have_out=1;
      if(s.out_packet!==e.packet) `uvm_fatal("Q_COMPARE",$sformatf("actual=%h expected=%h",s.out_packet,e.packet))
      matched++;
    end
    if(s.in_fire) begin
      if($isunknown(s.in_packet)) `uvm_fatal("Q_INPUT_X","Unknown accepted input")
      acc=$signed(s.in_packet[82+:32]);bias=$signed(s.in_packet[114+:32]);exp=$signed(s.in_packet[146+:7]);
      q=quantize(acc,bias,exp,s.in_packet[153]);
      e.packet={q.saturated,q.q,s.in_packet[81:0]};e.accepted_at=s.cycle;e.unstalled=s.out_ready===1'b1;
      if(have_in && s.cycle==previous_in+1)ii1_inputs++;previous_in=s.cycle;have_in=1;
      pending.push_back(e);accepted++;
      quant_cov.sample(exp,s.in_packet[153],acc<0,q.saturated);
    end
    if(pending.size()>3) `uvm_fatal("Q_CAPACITY","Three-stage quantizer accepted more than three live entries")
  endfunction
  function void check_phase(uvm_phase phase);
    if(matched==0 || pending.size()!=0 || accepted!=matched+flushed)
      `uvm_error("Q_FINAL",$sformatf("accepted=%0d matched=%0d reset_dropped=%0d pending=%0d",accepted,matched,flushed,pending.size()))
  endfunction
endclass

class v2_quant_env extends uvm_env;
  `uvm_component_utils(v2_quant_env)
  v2_quant_driver driver;v2_quant_monitor monitor;v2_quant_scoreboard scoreboard;
  uvm_sequencer#(v2_quant_item) sequencer;
  function new(string name,uvm_component parent);super.new(name,parent);endfunction
  function void build_phase(uvm_phase phase);
    driver=v2_quant_driver::type_id::create("driver",this);
    monitor=v2_quant_monitor::type_id::create("monitor",this);
    scoreboard=v2_quant_scoreboard::type_id::create("scoreboard",this);
    sequencer=new("sequencer",this);
  endfunction
  function void connect_phase(uvm_phase phase);
    driver.seq_item_port.connect(sequencer.seq_item_export);monitor.ap.connect(scoreboard.imp);
  endfunction
endclass

class v2_pot_quantizer_test extends v2_unit_base;
  `uvm_component_utils(v2_pot_quantizer_test)
  v2_quant_env env;
  bit sink_done;
  function new(string name="v2_pot_quantizer_test",uvm_component parent=null);super.new(name,parent);endfunction
  function void build_phase(uvm_phase phase);super.build_phase(phase);env=v2_quant_env::type_id::create("env",this);endfunction
  task exercise();
    v2_quant_sequence seq;int sink_cycles;
    seq=v2_quant_sequence::type_id::create("seq");
    void'($value$plusargs("N_QUANT=%d",seq.count));sink_done=0;sink_cycles=0;
    fork
      begin
        while(!sink_done) begin
          @(negedge vif.clk);sink_cycles++;
          if(sink_cycles<=24)vif.quant_out_ready=1;
          else if(sink_cycles<=32)vif.quant_out_ready=0;
          else vif.quant_out_ready=($urandom_range(0,7)>2);
        end
      end
      begin
        // Reset with occupied elastic stages; scoreboard explicitly accounts for flushed transactions.
        clocks(80);@(negedge vif.clk);vif.rst=1;clocks(2);@(negedge vif.clk);vif.rst=0;
      end
      begin seq.start(env.sequencer);sink_done=1;end
    join
    @(negedge vif.clk);vif.quant_out_ready=1;clocks(8);
    expect_true(env.scoreboard.pending.size()==0,"quantizer failed to drain");
    expect_true(env.scoreboard.matched>100,"quantizer regression must compare real responses");
    expect_true(env.scoreboard.stalls>0,"backpressure scenario was not exercised");
    expect_true(env.scoreboard.flushed>0,"reset did not flush any live quantizer item");
    expect_true(env.scoreboard.ii1_inputs>10 && env.scoreboard.ii1_outputs>10,"continuous input/output throughput II=1 was not exercised");
    expect_true(env.scoreboard.exact_latency_checks>10,"exact three-cycle latency was not exercised");
    checks+=env.scoreboard.matched;
  endtask
endclass
