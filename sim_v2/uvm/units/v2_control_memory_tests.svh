class v2_operand_store_test extends v2_unit_base;
  `uvm_component_utils(v2_operand_store_test)
  function new(string name="v2_operand_store_test",uvm_component parent=null);super.new(name,parent);endfunction
  task write_word(int region,int address,bit [127:0] data,bit [15:0] strobe,int code=0);
    bit [161:0] load;bit [25:0] response;
    load={strobe,data,16'(address),2'(region)};response={8'(code),16'(address),2'(region)};
    `V2_SEND(vif.store_load_valid,vif.store_load_ready,vif.store_load_payload,load)
    `V2_WAIT(vif.store_load_rsp_valid,"operand_store load response missing")
    expect_true(vif.store_load_rsp_payload===response,"load response region/address/error code");
    expect_true(vif.store_load_idle===1'b0,"load_idle asserted before response consumption");
    repeat(3)begin clocks();expect_true(vif.store_load_rsp_valid===1'b1 && vif.store_load_rsp_payload===response,"load response stalled stability");end
    @(negedge vif.clk);vif.store_load_rsp_ready=1;clocks();@(negedge vif.clk);vif.store_load_rsp_ready=0;
    clocks();expect_true(vif.store_load_idle===1'b1,"load response consumption did not restore load_idle");
  endtask
  task exercise();
    bit [127:0] data,qword;bit [2*P*T-1:0] raw;bit [P*T-1:0] signs;
    bit [8*C-1:0] weight;meta_t act_tags[2];bit [46:0] wtags[4];
    bit [3:0] seen;int id;logic [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] held_act;
    @(negedge vif.clk);vif.store_load_enable=1;
    qword='0;qword[31:0]=-12345;qword[38:32]=-5;qword[95:64]=54321;qword[102:96]=3;
    write_word(3,0,qword,16'hffff);
    expect_true(vif.store_qtable[127:0]===qword,"qtable LSB-first two-channel layout");
    data='1;write_word(3,0,data,16'h0001);qword[7:0]=8'hff;
    expect_true(vif.store_qtable[127:0]===qword,"byte strobe modified unwritten qtable bytes");
    write_word(3,0,'0,16'h0000);
    expect_true(vif.store_qtable[127:0]===qword,"zero strobe must be a no-op");
    write_word(3,(8*C+15)/16,'1,16'hffff,1);
    expect_true(vif.store_qtable[127:0]===qword,"out-of-range write changed memory");
    raw='0;signs='0;
    for(int l=0;l<P*T;l++)begin raw[2*l+:2]=(l+1)%4;signs[l]=(l%3==0);end
    for(int word=0;word<(2*P*T+127)/128;word++)begin
      data='0;for(int b=0;b<128;b++)if(word*128+b<2*P*T)data[b]=raw[word*128+b];
      write_word(0,word,data,16'hffff);
    end
    for(int word=0;word<(P*T+127)/128;word++)begin
      data='0;for(int b=0;b<128;b++)if(word*128+b<P*T)data[b]=signs[word*128+b];
      write_word(1,word,data,16'hffff);
    end
    weight='0;for(int c=0;c<C;c++)weight[8*c+:8]=(c*37+3);
    for(int word=0;word<C/16;word++)write_word(2,word,weight[128*word+:128],16'hffff);
    @(negedge vif.clk);vif.store_load_enable=0;#1ns;
    expect_true(vif.store_load_ready===1'b0,"busy store accepted host writes");
    // Fill independent response reservations while both consumers stall.
    for(int j=0;j<2;j++)begin
      act_tags[j]=tile_meta(j,j,0,0,'1,'1,j==1);
      `V2_SEND(vif.store_act_req_valid,vif.store_act_req_ready,vif.store_act_req_payload,act_tags[j])
    end
    for(int j=0;j<4;j++)begin
      wtags[j]='0;wtags[j][15:0]=16'h42;wtags[j][17:16]=j;wtags[j][33:18]=j+10;wtags[j][36:34]=3;
      `V2_SEND(vif.store_w_req_valid,vif.store_w_req_ready,vif.store_w_req_payload,wtags[j])
    end
    clocks(4);
    expect_true(vif.store_act_req_ready===1'b0 && vif.store_w_req_ready===1'b0,"read FIFO reservations overcommitted response capacity");
    `V2_WAIT(vif.store_act_rsp_valid,"ACT read never returned")
    held_act=vif.store_act_rsp_payload;seen=0;
    // ACT stall must not block WEIGHT completion; WEIGHT response order is not constrained.
    for(int j=0;j<4;j++)begin
      `V2_WAIT(vif.store_w_rsp_valid,"weight read never returned")
      id=vif.store_w_rsp_payload[17:16];
      expect_true(!seen[id] && vif.store_w_rsp_payload[46:0]===wtags[id],"weight response duplicated or lost request identity");seen[id]=1;
      expect_true(vif.store_w_rsp_payload[47+:8*C]===weight,"weight row contents/lane order");
      expect_true(vif.store_act_rsp_valid===1'b1 && vif.store_act_rsp_payload===held_act,"weight progress corrupted blocked ACT response");
      @(negedge vif.clk);vif.store_w_rsp_ready=1;clocks();@(negedge vif.clk);vif.store_w_rsp_ready=0;
    end
    expect_true(seen==4'b1111,"weight response count");
    for(int j=0;j<2;j++)begin
      `V2_WAIT(vif.store_act_rsp_valid,"ACT response dropped")
      expect_true(vif.store_act_rsp_payload==={signs,raw,act_tags[j]},"ACT response ordered tag/BG/sign mismatch");
      @(negedge vif.clk);vif.store_act_rsp_ready=1;clocks();@(negedge vif.clk);vif.store_act_rsp_ready=0;
    end
    clocks(3);expect_true(vif.store_act_rsp_valid===1'b0 && vif.store_w_rsp_valid===1'b0,"unsolicited read response");
    reset_dut();
    expect_true(vif.store_qtable[127:0]===qword,"reset must preserve RAM contents");
    expect_true(vif.store_act_rsp_valid===1'b0 && vif.store_w_rsp_valid===1'b0 && vif.store_load_rsp_valid===1'b0,"reset did not flush response control");
  endtask
endclass

class v2_job_controller_test extends v2_unit_base;
  `uvm_component_utils(v2_job_controller_test)
  function new(string name="v2_job_controller_test",uvm_component parent=null);super.new(name,parent);endfunction
  task bad_command(bit [127:0] cmd,int code,int check_cycles=1);
    logic [279:0] held;
    `V2_SEND(vif.ctl_cmd_valid,vif.ctl_cmd_ready,vif.ctl_cmd_payload,cmd)
    expect_true(vif.ctl_context===cmd,"controller failed to latch command context");
    for(int cycle=0;cycle<=C;cycle++)begin
      @(negedge vif.clk);
      expect_true(vif.ctl_start===1'b0 && vif.ctl_run_enable===1'b0 && vif.ctl_emit_enable===1'b0,"illegal command started computation");
      if(vif.ctl_status_valid===1'b1)break;
      if(cycle==C)`uvm_fatal("CTL_TIMEOUT","illegal command did not return status")
    end
    held=vif.ctl_status_payload;
    expect_true(held[15:0]===cmd[23:8] && held[23:16]===8'(code),"command validation priority/error code");
    expect_true(held[87:24]===64'(check_cycles),"CHECK must stop on the first failing channel");
    expect_true(held[119:88]===32'd0 && held[151:120]===32'd0 && held[215:184]===32'd0,"error command issued MAC or outputs");
    repeat(5)begin
      clocks();expect_true(vif.ctl_status_valid===1'b1 && vif.ctl_status_payload===held,"STATUS counters changed under backpressure");
      expect_true(vif.ctl_cmd_ready===1'b0 && vif.ctl_load_enable===1'b0 && vif.ctl_busy===1'b1,"STATUS ownership/admission");
      expect_true(vif.ctl_context===cmd,"context changed before status fire");
    end
    @(negedge vif.clk);vif.ctl_status_ready=1;clocks();@(negedge vif.clk);vif.ctl_status_ready=0;
    clocks();expect_true(vif.ctl_busy===1'b0 && vif.ctl_cmd_ready===1'b1,"status acceptance did not return IDLE");
  endtask
  task exercise();
    bit [127:0] cmd;
    @(negedge vif.clk);vif.ctl_load_idle=1;vif.ctl_qtable='0;
    vif.ctl_join_empty=1;vif.ctl_pipe_empty=1;vif.ctl_frontend_idle=1;
    clocks();expect_true(vif.ctl_load_enable===1'b1 && vif.ctl_cmd_ready===1'b1,"IDLE command/load admission");
    @(negedge vif.clk);vif.ctl_load_valid=1;#1ns;expect_true(vif.ctl_cmd_ready===1'b0,"load must have priority over command");
    vif.ctl_load_valid=0;vif.ctl_load_idle=0;#1ns;expect_true(vif.ctl_cmd_ready===1'b0,"unconsumed load response must block command");
    vif.ctl_load_idle=1;
    for(int testcase=0;testcase<9;testcase++)begin
      cmd=command();vif.ctl_qtable='0;
      case(testcase)
        0:cmd[7:0]=0;
        1:begin cmd[127]=1;cmd[91:88]=0;end
        2:cmd[91:88]=0;
        3:cmd[55:24]=32'hffffffff;
        4:cmd[114:111]=5;
        5:cmd[118:115]=6;
        6:vif.ctl_qtable[32+:7]=7'd32;
        7:vif.ctl_qtable[39]=1;
        8:begin cmd[122:119]=6;vif.ctl_qtable[39]=1;end
      endcase
      bad_command(cmd,(testcase<=1)?1:(testcase<=3)?2:(testcase<=5 || testcase==8)?3:4);
    end
    vif.ctl_qtable='0;
    vif.ctl_qtable[64*(C-1)+32+:7]=-7'sd32;
    bad_command(command(1,C,1,4),4,C);
    // Channel 1 closes this job before the uninitialized channel 2 is consumed.
    vif.ctl_qtable='x;
    vif.ctl_qtable[127:0]='0;
    vif.ctl_qtable[64+39]=1'b1;
    bad_command(command(1,C,1,4),4,2);
    // Valid setup/start/RUN/reset; completion and concurrent events are
    // exercised by v2_job_controller_completion_test.
    @(negedge vif.clk);vif.ctl_qtable='0;vif.ctl_qtable[64*2+39]=1;cmd=command(1,1,1,4);
    `V2_SEND(vif.ctl_cmd_valid,vif.ctl_cmd_ready,vif.ctl_cmd_payload,cmd)
    `V2_WAIT(vif.ctl_start,"legal command did not start (inactive qparams must be ignored)")
    expect_true(vif.ctl_context===cmd && vif.ctl_mac_enable===1'b0,"START context / MAC clear exclusion");
    clocks();expect_true(vif.ctl_start===1'b0 && vif.ctl_run_enable===1'b1 && vif.ctl_mac_enable===1'b1,"START must last one cycle then RUN");
    clocks(5);expect_true(vif.ctl_emit_enable===1'b0 && vif.ctl_status_valid===1'b0,"RUN completed without final-tile closure");
    reset_dut();expect_true(vif.ctl_busy===1'b0 && vif.ctl_start===1'b0 && vif.ctl_status_valid===1'b0,"RUN reset cancellation");
  endtask
endclass

class v2_job_controller_completion_test extends v2_unit_base;
  `uvm_component_utils(v2_job_controller_completion_test)
  function new(string name="v2_job_controller_completion_test",uvm_component parent=null);super.new(name,parent);endfunction
  // Drive only public events; the scoreboard expectations do not read FSM state.
  task complete_job(bit empty_job);
    bit [127:0] cmd;
    logic [279:0] held_status;
    int packs;
    packs=empty_job ? 0 : 3;
    cmd=command(1,2,17,4);
    @(negedge vif.clk);
    vif.ctl_load_idle=1;
    vif.ctl_qtable='0;
    vif.ctl_join_empty=0;
    vif.ctl_pipe_empty=0;
    vif.ctl_frontend_idle=0;
    `V2_SEND(vif.ctl_cmd_valid,vif.ctl_cmd_ready,vif.ctl_cmd_payload,cmd)
    `V2_WAIT(vif.ctl_start,"legal command did not reach START")
    clocks();
    expect_true(vif.ctl_run_enable===1'b1,"START to RUN");
    if(!empty_job) begin
      // 3 issues, 2 retires; the middle edge has simultaneous issue/retire.
      @(negedge vif.clk);vif.ctl_issue_fire=1;
      clocks();
      @(negedge vif.clk);vif.ctl_mac_retire=1;
      clocks(2);
      @(negedge vif.clk);vif.ctl_issue_fire=0;vif.ctl_mac_retire=0;
    end
    // Four descriptors for ACT4/K17. Consecutive close events are legal.
    for(int seq=0;seq<4;seq++) begin
      @(negedge vif.clk);
      vif.ctl_tile_issued_valid=1;
      vif.ctl_tile_issued={1'(seq==3),5'((seq%2)==0 ? 16 : 1),
                           5'((seq==0) ? packs : 0),16'(seq)};
      clocks();
    end
    @(negedge vif.clk);vif.ctl_tile_issued_valid=0;
    expect_true(vif.ctl_run_enable===1'b0 && vif.ctl_mac_enable===1'b1,
                "final empty descriptor must enter DRAIN");
    // Keep the payload visible while valid=0: it must not be counted twice.
    clocks(3);
    expect_true(vif.ctl_emit_enable===1'b0,"DRAIN cannot ignore owner/pipe gates");
    if(!empty_job) begin
      @(negedge vif.clk);vif.ctl_mac_retire=1;
      clocks();
      @(negedge vif.clk);vif.ctl_mac_retire=0;
    end
    vif.ctl_join_empty=1;vif.ctl_pipe_empty=1;
    clocks(2);
    expect_true(vif.ctl_emit_enable===1'b0,"frontend ownership must also drain");
    @(negedge vif.clk);vif.ctl_frontend_idle=1;
    clocks();
    expect_true(vif.ctl_emit_enable===1'b1,"drained closed job must enter EMIT");
    @(negedge vif.clk);vif.ctl_out_fire=1;vif.ctl_out_last=0;
    clocks();
    @(negedge vif.clk);vif.ctl_out_fire=0;vif.ctl_out_last=1;vif.ctl_out_stall=1;
    repeat(5) begin
      clocks();
      expect_true(vif.ctl_status_valid===1'b0,"last valid without fire cannot complete");
    end
    @(negedge vif.clk);vif.ctl_out_fire=1;vif.ctl_out_stall=0;
    clocks();
    @(negedge vif.clk);vif.ctl_out_fire=0;vif.ctl_out_last=0;
    held_status=vif.ctl_status_payload;
    expect_true(vif.ctl_status_valid===1'b1,"last acceptance must publish status");
    expect_true(held_status[23:16]===8'd0,"success status code");
    expect_true(held_status[119:88]===32'(packs) && held_status[151:120]===32'(packs),
                "simultaneous issue/retire accounting");
    expect_true(held_status[183:152]===32'(34-packs),"empty/final tile skipped accounting");
    expect_true(held_status[215:184]===32'd2 && held_status[279:216]===64'd5,
                "last output and stalled-last statistics");
    repeat(5) begin
      clocks();
      expect_true(vif.ctl_status_payload===held_status && vif.ctl_status_valid===1'b1,
                  "all status counters frozen under stall");
      expect_true(vif.ctl_context===cmd && !vif.ctl_cmd_ready && !vif.ctl_load_enable,
                  "context and admission locked through status");
    end
    @(negedge vif.clk);vif.ctl_status_ready=1;
    clocks();
    @(negedge vif.clk);vif.ctl_status_ready=0;
    expect_true(vif.ctl_busy===1'b0 && vif.ctl_cmd_ready===1'b1,"return to IDLE");
  endtask
  task exercise();
    complete_job(0);
    complete_job(1);
  endtask
endclass
