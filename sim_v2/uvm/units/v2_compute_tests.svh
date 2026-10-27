class v2_operand_join_test extends v2_unit_base;
  `uvm_component_utils(v2_operand_join_test)
  function new(string name="v2_operand_join_test",uvm_component parent=null);super.new(name,parent);endfunction
  task push_issue(bit [`V2_ISSUE_W-1:0] packet,output bit [`V2_W_REQ_W-1:0] request);
    bit accepted;int wait_count;logic [46:0] held;
    @(negedge vif.clk);vif.join_issue_payload=packet;vif.join_issue_valid=1;vif.join_w_req_ready=0;
    #1ns;held=vif.join_w_req_payload;
    repeat(3)begin
      @(posedge vif.clk);
      expect_true(vif.join_w_req_valid===1'b1,"join request valid must not depend on ready");
      expect_true(vif.join_w_req_payload===held && vif.join_issue_ready===1'b0,"join request hold / atomic acceptance");
    end
    @(negedge vif.clk);vif.join_w_req_ready=1;accepted=0;wait_count=0;
    while(!accepted)begin
      @(posedge vif.clk);wait_count++;
      expect_true(vif.join_issue_fire===(vif.join_issue_valid && vif.join_issue_ready),"issue_fire observation mismatch");
      expect_true((vif.join_issue_valid && vif.join_issue_ready)===(vif.join_w_req_valid && vif.join_w_req_ready),"issue/w_req must fire atomically");
      if(vif.join_issue_ready===1'b1)begin request=vif.join_w_req_payload;accepted=1;end
      if(wait_count>128)`uvm_fatal("JOIN_TIMEOUT","No issue acceptance")
    end
    expect_true(request[15:0]===packet[15:0] && request[33:18]===packet[31:16] &&
          request[36:34]===packet[35:33] && request[46:37]===(packet[51:42]+packet[TM+:4]),"join weight request tags/k_abs");
    @(negedge vif.clk);vif.join_issue_valid=0;
  endtask
  task exercise();
    bit [`V2_ISSUE_W-1:0] packets[4];bit [46:0] reqs[4];bit [8*C-1:0] weights[4];
    bit [`V2_MAC_W-1:0] expected[4];bit [`V2_W_RSP_W-1:0] response;
    bit [3:0] slots;meta_t meta;int n;
    n=3;
    @(negedge vif.clk);vif.join_context=command(2,n,17);vif.join_start=1;
    clocks();@(negedge vif.clk);vif.join_start=0;
    for(int batch=0;batch<3;batch++)begin
      slots=0;
      for(int j=0;j<4;j++)begin
        meta=tile_meta(batch*4+j,j%2,j%6,0,P'(3),'1,0);
        packets[j]='0;packets[j][0+:TM]=meta;packets[j][TM+:4]=j;
        for(int t=0;t<P;t++)begin packets[j][TM+4+2*t+:2]=(t<2)?(t+j)%4:0;packets[j][TM+4+2*P+t]=(t<2)?(t%2):0;end
        push_issue(packets[j],reqs[j]);
        expect_true(!slots[reqs[j][17:16]],"req_id reused before previous MAC retired");slots[reqs[j][17:16]]=1;
        weights[j]='0;expected[j]='0;
        for(int c=0;c<C;c++)weights[j][8*c+:8]=(17*j+c+1);
        expected[j][15:0]=meta[15:0];expected[j][31:16]=meta[31:16];expected[j][34:32]=meta[35:33];expected[j][44:35]=j;
        expected[j][45+:2*P]=packets[j][TM+4+:2*P];expected[j][45+2*P+:P]=packets[j][TM+4+2*P+:P];
        for(int c=0;c<n;c++)expected[j][45+3*P+8*c+:8]=weights[j][8*c+:8];
      end
      #1ns;expect_true(vif.join_issue_ready===1'b0,"full join must reserve no fifth slot");
      // Responses arrive in reverse order; head must block all later MAC packets.
      for(int j=3;j>=0;j--)begin
        if(j!=0)expect_true(vif.join_mac_valid===1'b0,"join bypassed missing head response");
        response={weights[j],reqs[j]};
        `V2_SEND(vif.join_w_rsp_valid,vif.join_w_rsp_ready,vif.join_w_rsp_payload,response)
      end
      for(int j=0;j<4;j++)begin
        `V2_WAIT(vif.join_mac_valid,"join did not emit completed head")
        expect_true(vif.join_mac_payload===expected[j],"join reordered, mismatched or failed channel padding mask");
        repeat(3)begin clocks();expect_true(vif.join_mac_valid===1'b1 && vif.join_mac_payload===expected[j],"join output hold");end
        @(negedge vif.clk);vif.join_mac_ready=1;clocks();@(negedge vif.clk);vif.join_mac_ready=0;
      end
      clocks(2);expect_true(vif.join_join_empty===1'b1 && vif.join_mac_valid===1'b0,"join leaked occupancy/duplicated packet");
    end
    // Reset clears reserved slots without creating a phantom response/retirement.
    push_issue(packets[0],reqs[0]);reset_dut();
    expect_true(vif.join_join_empty===1'b1 && vif.join_mac_valid===1'b0,"join reset retained an outstanding slot");
  endtask
endclass

class v2_dsp_mac_array_test extends v2_unit_base;
  `uvm_component_utils(v2_dsp_mac_array_test)
  // Persistent scoreboard counters span all six job shapes/modes.
  int unsigned array_accepted, array_committed;
  function new(string name="v2_dsp_mac_array_test",uvm_component parent=null);super.new(name,parent);endfunction
  task exercise();
    bit [`V2_MAC_W-1:0] pipe[$],packet,retired;int due[$],ignored;
    longint signed sums[P][C];int signed coefficient,w,g;bit retiring;
    int m,n,directed_accepted;
    array_accepted=0;array_committed=0;
    // Exercise the physical highest lanes as active data, then verify odd-tail
    // masking. A fixed M=2 would hide the P8 top-token BG/sign slice defect.
    for(int shape=0;shape<3;shape++)for(int mode=0;mode<2;mode++)begin
      case(shape)
        0:begin m=P;n=C;end
        1:begin m=P-1;n=C-1;end
        default:begin m=1;n=1;end
      endcase
      directed_accepted=0;
      foreach(sums[t,c])sums[t][c]=0;pipe.delete();due.delete();
      @(negedge vif.clk);vif.array_context=command(m,n,32,12,mode?4:8);vif.array_start=1;vif.array_mac_valid=0;
      clocks();@(negedge vif.clk);vif.array_start=0;vif.array_mac_enable=1;
      for(int cycle=0;cycle<136;cycle++)begin
        if(cycle>0)@(negedge vif.clk);
        packet='0;packet[15:0]=16'h42;packet[31:16]=cycle;packet[34:32]=cycle%6;packet[44:35]=cycle%32;
        for(int t=0;t<P;t++)begin packet[45+2*t+:2]=$urandom;packet[45+2*P+t]=$urandom;end
        for(int c=0;c<C;c++)packet[45+3*P+8*c+:8]=$urandom;
        if(cycle<6)begin
          // Each g=0..5 has a guaranteed accepted directed packet. The highest
          // active token has BG[1]=1 and sign=1; the highest active channel is
          // nonzero. W4 upper-nibble noise remains irrelevant to the oracle.
          packet[45+2*(m-1)+:2]=cycle%2 ? 2'b11 : 2'b10;
          packet[45+2*P+(m-1)]=1'b1;
          packet[45+3*P+8*(n-1)+:8]=mode ? 8'ha9 : 8'hf9;
        end
        vif.array_mac_payload=packet;vif.array_mac_valid=(cycle<6 || (cycle<128 && cycle%4!=2));
        @(posedge vif.clk);
        retiring=(due.size()>0 && due[0]==cycle);
        expect_true(vif.array_mac_retire_valid===retiring,"MAC retire must match the E1/E4 three-cycle shadow pipeline");
        if(retiring)begin
          retired=pipe.pop_front();ignored=due.pop_front();
          expect_true(vif.array_mac_retire_payload===retired[44:0],"MAC retire tag/age mismatch");
          g=retired[34:32];
          for(int t=0;t<m;t++)begin
            coefficient=int'(retired[45+2*t+:2])+int'(retired[45+2*P+t] && g==0);
            if(retired[45+2*P+t])coefficient=-coefficient;
            for(int c=0;c<n;c++)begin
              if(mode)w=$signed(retired[45+3*P+8*c+:4]);else w=$signed(retired[45+3*P+8*c+:8]);
              sums[t][c]+=longint'(coefficient)*w*(64'sd1<<(2*g));
            end
          end
          array_committed++;
        end
        if(vif.array_mac_valid)begin
          expect_true(vif.array_mac_ready===1'b1,"RUN/DRAIN array must accept every MAC cycle");
          if(cycle<6)directed_accepted++;
          pipe.push_back(packet);due.push_back(cycle+3);array_accepted++;
        end
        #1ps;
        for(int t=0;t<P;t++)for(int c=0;c<C;c++)
          expect_true(vif.array_sum_tile[32*(t*C+c)+:32]===32'(sums[t][c]),$sformatf("array shape=%0d W%0d sum/mask/layout t=%0d c=%0d",shape,mode?4:8,t,c));
        expect_true(vif.array_pipe_empty===(pipe.size()==0),"array pipe_empty ignores in-flight data");
      end
      expect_true(pipe.size()==0,"array failed to drain bubbles");
      expect_true(directed_accepted==6,"highest-active-lane directed g=0..5 packets were not all accepted");
      @(negedge vif.clk);vif.array_mac_enable=0;clocks();expect_true(vif.array_mac_ready===1'b0,"array accepted outside RUN/DRAIN");
    end
  endtask
  // Final conservation belongs to the UVM check phase, after all stimulus.
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    expect_true(array_accepted==array_committed && array_committed>0,
                $sformatf("array retirement accounting accepted=%0d committed=%0d",
                          array_accepted,array_committed));
  endfunction
endclass

class v2_result_reader_test extends v2_unit_base;
  `uvm_component_utils(v2_result_reader_test)
  function new(string name="v2_result_reader_test",uvm_component parent=null);super.new(name,parent);endfunction
  task exercise();
    bit [`V2_QIN_W-1:0] expected;bit [127:0] ctx;bit [81:0] meta;
    int signed acc,bias,exp;int m,n;
    for(int shape=0;shape<2;shape++)for(int fmt=0;fmt<2;fmt++)begin
      m=shape==0 ? 2 : 1;n=shape==0 ? 3 : 1;
      ctx=command(m,n,17,8,8,fmt?4:8);
      @(negedge vif.clk);vif.reader_context=ctx;vif.reader_start=1;vif.reader_emit_enable=0;vif.reader_qin_ready=0;
      for(int t=0;t<P;t++)for(int c=0;c<C;c++)vif.reader_sum_tile[32*(t*C+c)+:32]=((t+1)*1000-c*17);
      for(int c=0;c<C;c++)begin vif.reader_qtable[64*c+:64]='0;vif.reader_qtable[64*c+:32]=-c*23;vif.reader_qtable[64*c+32+:7]=7'(c-1);end
      clocks();@(negedge vif.clk);vif.reader_start=0;clocks(3);
      expect_true(vif.reader_qin_valid===1'b0,"reader emitted before EMIT");
      @(negedge vif.clk);vif.reader_emit_enable=1;
      for(int t=0;t<m;t++)for(int c=0;c<n;c++)begin
        `V2_WAIT(vif.reader_qin_valid,"reader never emitted next element")
        acc=(t+1)*1000-c*17;bias=-c*23;exp=c-1;meta=result_meta(ctx,t,c);
        expected={1'(fmt),7'(exp),32'(bias),32'(acc),meta};
        expect_true(vif.reader_qin_payload===expected,"reader token-major metadata/acc/qparam association");
        if(m==1 && n==1)
          expect_true(vif.reader_qin_payload[81:80]===2'b11,"single-element result must assert first and last together");
        repeat(1+c)begin clocks();expect_true(vif.reader_qin_valid===1'b1 && vif.reader_qin_payload===expected,"reader cursor advanced during stall");end
        @(negedge vif.clk);vif.reader_qin_ready=1;clocks();@(negedge vif.clk);vif.reader_qin_ready=0;
      end
      clocks(3);expect_true(vif.reader_qin_valid===1'b0,"reader emitted more than M*N results");
      @(negedge vif.clk);vif.reader_emit_enable=0;
    end
  endtask
endclass
