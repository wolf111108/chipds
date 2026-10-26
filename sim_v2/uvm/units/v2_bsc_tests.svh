class v2_bsc_zero_mask_test extends v2_unit_base;
  `uvm_component_utils(v2_bsc_zero_mask_test)
  function new(string name="v2_bsc_zero_mask_test",uvm_component parent=null);super.new(name,parent);endfunction
  task exercise();
    mask_result_t e;
    for(int i=0;i<600;i++) begin
      @(negedge vif.clk);
      for(int l=0;l<P*T;l++) begin vif.mask_raw_bg[2*l+:2]=$urandom;vif.mask_sign[l]=$urandom;end
      vif.mask_token_mask=$urandom;vif.mask_k_mask=$urandom;
      vif.mask_bg_index=i%6;vif.mask_skip_enable=i%2;
      case(i)
        0:begin vif.mask_raw_bg='0;vif.mask_sign='0;vif.mask_token_mask='1;vif.mask_k_mask='1;vif.mask_skip_enable=1;end
        1:begin vif.mask_raw_bg='1;vif.mask_sign='1;vif.mask_token_mask='1;vif.mask_k_mask='1;vif.mask_bg_index=0;vif.mask_skip_enable=1;end
        2:begin vif.mask_raw_bg='1;vif.mask_sign='1;vif.mask_token_mask='1;vif.mask_k_mask='1;vif.mask_bg_index=1;vif.mask_skip_enable=1;end
        3:begin vif.mask_token_mask='0;vif.mask_k_mask='1;end
        4:begin vif.mask_token_mask='1;vif.mask_k_mask=16'h0001;vif.mask_bg_index=0;end
        5:begin vif.mask_raw_bg='0;vif.mask_sign='0;vif.mask_k_mask='1;vif.mask_skip_enable=0;end
      endcase
      e=zero_mask(vif.mask_raw_bg,vif.mask_sign,vif.mask_token_mask,vif.mask_k_mask,vif.mask_bg_index,vif.mask_skip_enable);
      #1ns;
      expect_true(vif.mask_normalized_bg===e.bg,$sformatf("normalized BG, vector %0d",i));
      expect_true(vif.mask_masked_sign===e.sign,"both sign and BG padding must be zero");
      expect_true(vif.mask_keep===e.keep,"compensation-aware keep mismatch");
      expect_true(vif.mask_rank===e.rank,"exclusive prefix rank mismatch");
      expect_true(vif.mask_edn===e.edn,"EDN must count 0 through 16");
    end
  endtask
endclass

class v2_bsc_addr_compact_test extends v2_unit_base;
  `uvm_component_utils(v2_bsc_addr_compact_test)
  function new(string name="v2_bsc_addr_compact_test",uvm_component parent=null);super.new(name,parent);endfunction
  task exercise();
    int count,n;bit [15:0] keep;bit [63:0] expected;
    count=1024;void'($value$plusargs("N_MASKS=%d",count));
    for(int i=0;i<count;i++) begin
      keep=(count>=65536)?16'(i):16'($urandom);
      if(count<65536) case(i) 0:keep=0;1:keep=1;2:keep=16'h8000;3:keep=16'hffff;4:keep=16'h5555;5:keep=16'haaaa;endcase
      vif.compact_keep=keep;vif.compact_rank='0;n=0;
      for(int k=0;k<16;k++) begin vif.compact_rank[5*k+:5]=n;if(keep[k])n++;end
      expected=compact_addresses(keep);#1ns;
      expect_true(vif.compact_addr_list===expected,$sformatf("ordered compact mismatch keep=%h",keep));
    end
  endtask
endclass

class v2_bsc_prepare_bank_test extends v2_unit_base;
  `uvm_component_utils(v2_bsc_prepare_bank_test)
  function new(string name="v2_bsc_prepare_bank_test",uvm_component parent=null);super.new(name,parent);endfunction
  task exercise();
    meta_t meta;mask_result_t e;desc_t desc;
    bit [2*P*T-1:0] raw;bit [P*T-1:0] signs;
    bit [`V2_TILE_META_W+`V2_BG_BITS+`V2_SIGN_BITS-1:0] tile;
    for(int i=0;i<12;i++) begin
      raw='0;signs='0;
      for(int l=0;l<P*T;l++) begin raw[2*l+:2]=(i==0)?0:2'($urandom);signs[l]=(i==0)?0:(i==1)?1:1'($urandom);end
      if(i==1)raw='1;
      meta=tile_meta(i,i%2,i%6,0,(i==2)?P'(1):{P{1'b1}},(i==3)?16'h0001:16'hffff,i==11);
      e=zero_mask(raw,signs,meta[52+:P],meta[52+P+:16],meta[35:33],i!=4);
      desc=descriptor(meta,e);tile={signs,raw,meta};
      expect_true(vif.bank_free===1'b1,"bank must be FREE before reserve");
      @(negedge vif.clk);vif.bank_reserve=1;vif.bank_reserve_meta=meta;vif.bank_skip_enable=(i!=4);
      clocks();@(negedge vif.clk);vif.bank_reserve=0;
      `V2_SEND(vif.bank_tile_valid,vif.bank_tile_ready,vif.bank_tile_payload,tile)
      `V2_WAIT(vif.bank_desc_valid,"bank never published descriptor")
      expect_true(vif.bank_desc_payload===desc,"bank descriptor arithmetic/tag mismatch");
      repeat(5)begin clocks();expect_true(vif.bank_desc_valid===1'b1 && vif.bank_desc_payload===desc,"bank desc must hold while stalled");end
      @(negedge vif.clk);vif.bank_desc_ready=1;clocks();@(negedge vif.clk);vif.bank_desc_ready=0;
      for(int k=0;k<16;k++) if(e.keep[k]) begin
        vif.bank_lookup_k=k;#1ns;
        for(int t=0;t<P;t++) begin
          expect_true(vif.bank_lookup_bg[2*t+:2]===e.bg[2*(t*T+k)+:2],"bank lookup BG");
          expect_true(vif.bank_lookup_sign[t]===e.sign[t*T+k],"bank lookup sign");
        end
      end
      @(negedge vif.clk);vif.bank_release=1;clocks();@(negedge vif.clk);vif.bank_release=0;
      expect_true(vif.bank_free===1'b1,"bank release must restore ownership");
    end
    // A reserve is canceled by reset; no descriptor may survive.
    @(negedge vif.clk);vif.bank_reserve=1;vif.bank_reserve_meta=meta;clocks();
    @(negedge vif.clk);vif.bank_reserve=0;reset_dut();
    expect_true(vif.bank_free===1'b1 && vif.bank_desc_valid===1'b0,"bank reset did not cancel FETCH");
  endtask
endclass

class v2_sparse_issue_test extends v2_unit_base;
  `uvm_component_utils(v2_sparse_issue_test)
  function new(string name="v2_sparse_issue_test",uvm_component parent=null);super.new(name,parent);endfunction
  task exercise();
    meta_t meta;mask_result_t e;desc_t d;
    bit [`V2_ISSUE_W-1:0] expected,held;
    bit held_valid,closed;int seen,releases;int counts[5]='{0,1,4,15,16};
    @(negedge vif.clk);vif.issue_start=1;clocks();@(negedge vif.clk);vif.issue_start=0;vif.issue_run_enable=1;
    for(int i=0;i<10;i++)begin
      e='0;e.edn=(i==9)?0:counts[i%5];
      for(int k=0;k<e.edn;k++)begin e.keep[k]=1;e.addresses[4*k+:4]=k;end
      meta=tile_meta(i,i%2,i%6,0,'1,'1,i==9);d=descriptor(meta,e);
      `V2_SEND(vif.issue_desc_valid,vif.issue_desc_ready,vif.issue_desc_payload,d)
      seen=0;releases=0;closed=0;held_valid=0;
      for(int cycle=0;cycle<128 && !closed;cycle++)begin
        if(cycle>0) @(negedge vif.clk);vif.issue_issue_ready=(cycle%5>=2);
        for(int t=0;t<P;t++)begin vif.issue_lookup_bg[2*t+:2]=(vif.issue_lookup_k+t)%4;vif.issue_lookup_sign[t]=(t%2);end
        @(posedge vif.clk);
        if(held_valid)expect_true(vif.issue_issue_valid===1'b1 && vif.issue_issue_payload===held,"issue changed while downstream stalled");
        held_valid=vif.issue_issue_valid===1'b1 && !vif.issue_issue_ready;held=vif.issue_issue_payload;
        if(vif.issue_issue_valid===1'b1)begin
          expect_true(seen<e.edn,"issue produced too many K positions");
          expect_true(vif.issue_lookup_bank===meta[32] && vif.issue_lookup_k===e.addresses[4*seen+:4],"lookup cursor/bank incorrect");
          expected={vif.issue_lookup_sign,vif.issue_lookup_bg,4'(seen),meta};
          expect_true(vif.issue_issue_payload===expected,"issue packet order or BG mismatch");
          if(vif.issue_issue_ready)seen++;
        end
        if(vif.issue_release_valid===1'b1)begin
          releases++;expect_true(vif.issue_release_payload==={meta[31:16],meta[32]},"release tag");
        end
        if(vif.issue_tile_issued_valid===1'b1)begin
          expect_true(vif.issue_tile_issued_payload==={meta[TM-1],5'd16,e.edn,meta[31:16]},"tile_issued counts/final tag");closed=1;
        end
      end
      expect_true(closed && seen==e.edn && releases==1,"empty/nonempty descriptor must close once after exactly EDN fires");
      @(negedge vif.clk);vif.issue_issue_ready=0;clocks(2);
      expect_true(vif.issue_tile_issued_valid===1'b0 && vif.issue_release_valid===1'b0,"CLOSE event repeated");
    end
  endtask
endclass

class v2_bsc_frontend_test extends v2_unit_base;
  `uvm_component_utils(v2_bsc_frontend_test)
  function new(string name="v2_bsc_frontend_test",uvm_component parent=null);super.new(name,parent);endfunction
  task exercise();
    meta_t requests[$],meta,expected_meta;
    int ready_at[$],due,req_count,desc_count,cycle,rel_due;
    bit owned[2],rsp_active;meta_t rsp_meta;
    bit [2*P*T-1:0] raw;bit [P*T-1:0] signs;
    mask_result_t result;desc_t expected_desc,held_desc;
    bit held,req_held;meta_t held_request;bit [16:0] release_tag;bit [2*P*T-1:0] expected_raw;
    mask_result_t lk_res;bit lk_pending,lk_bank;
    int m,n,kcount,G,S,g,seg;
    m=2;n=3;kcount=17;G=2;S=2;req_count=0;desc_count=0;rel_due=-1;
    owned[0]=0;owned[1]=0;rsp_active=0;held=0;req_held=0;lk_pending=0;lk_bank=0;
    @(negedge vif.clk);vif.front_context=command(m,n,kcount,4);vif.front_start=1;
    vif.front_lookup_bank=0;vif.front_lookup_k=0;
    clocks();@(negedge vif.clk);vif.front_start=0;vif.front_run_enable=1;
    for(cycle=0;cycle<400 && desc_count<G*S;cycle++)begin
      @(negedge vif.clk);
      vif.front_act_req_ready=(cycle%4!=0);vif.front_desc_ready=(cycle%5==3 && rel_due<0);
      vif.front_release_valid=0;
      if(rel_due>=0 && cycle>=rel_due)begin
        vif.front_release_valid=1;vif.front_release_payload=release_tag;rel_due=-1;
        owned[release_tag[0]]=0;
      end
      // The released descriptor leaves its bank ACTIVE for one cycle: the
      // normalized BG/signature must be readable through the public lookup port.
      if(lk_pending) begin
        vif.front_lookup_bank=lk_bank;
        for(int k=0;k<16;k++) begin
          vif.front_lookup_k=k;#1ps;
          for(int t=0;t<P;t++) begin
            expect_true(vif.front_lookup_bg[2*t+:2]===lk_res.bg[2*(t*T+k)+:2],"frontend lookup BG");
            expect_true(vif.front_lookup_sign[t]===lk_res.sign[t*T+k],"frontend lookup sign");
          end
        end
        vif.front_lookup_k=0;lk_pending=0;
      end
      if(!rsp_active && requests.size()>0 && ready_at[0]<=cycle)begin
        rsp_meta=requests.pop_front();due=ready_at.pop_front();rsp_active=1;
        raw='0;signs='0;if(!rsp_meta[16])for(int t=0;t<P;t++)for(int k=0;k<T;k++)raw[2*(t*T+k)+:2]=(t+k+1)%4;
        vif.front_act_rsp_payload={signs,raw,rsp_meta};
      end
      vif.front_act_rsp_valid=rsp_active;
      @(posedge vif.clk);
      if(req_held)expect_true(vif.front_act_req_valid===1'b1 && vif.front_act_req_payload===held_request,"frontend candidate request changed while stalled");
      req_held=vif.front_act_req_valid===1'b1 && !vif.front_act_req_ready;held_request=vif.front_act_req_payload;
      if(vif.front_act_req_valid===1'b1 && vif.front_act_req_ready)begin
        meta=vif.front_act_req_payload;
        g=G-1-req_count/S;seg=req_count%S;
        expected_meta=tile_meta(req_count,meta[32],g,seg,P'(3),seg==0?16'hffff:16'h0001,g==0 && seg==S-1);
        expect_true(req_count<G*S && meta===expected_meta,"frontend tile plan/tag/mask mismatch");
        expect_true(!owned[meta[32]],"frontend reused an owned bank");owned[meta[32]]=1;
        requests.push_back(meta);ready_at.push_back(cycle+2);req_count++;
      end
      if(rsp_active && vif.front_act_rsp_ready===1'b1)rsp_active=0;
      if(held)expect_true(vif.front_desc_valid===1'b1 && vif.front_desc_payload===held_desc,"frontend descriptor changed under stall");
      held=vif.front_desc_valid===1'b1 && !vif.front_desc_ready;held_desc=vif.front_desc_payload;
      if(vif.front_desc_valid===1'b1 && vif.front_desc_ready)begin
        meta=vif.front_desc_payload[0+:TM];g=G-1-desc_count/S;seg=desc_count%S;
        expected_meta=tile_meta(desc_count,meta[32],g,seg,P'(3),seg==0?16'hffff:16'h0001,g==0 && seg==S-1);
        expected_raw='0;if(!meta[16])for(int t=0;t<P;t++)for(int k=0;k<T;k++)expected_raw[2*(t*T+k)+:2]=(t+k+1)%4;
        result=zero_mask(expected_raw,'0,P'(3),seg==0?16'hffff:16'h0001,g,1);
        expected_desc=descriptor(expected_meta,result);
        expect_true(vif.front_desc_payload===expected_desc,"frontend descriptor ordering/normalization mismatch");
        lk_res=result;lk_bank=meta[32];lk_pending=1;
        release_tag={meta[31:16],meta[32]};rel_due=cycle+2;desc_count++;
      end
    end
    expect_true(desc_count==G*S && req_count==G*S,"frontend dropped empty/tail/final tile");
    // The loop stops after the last descriptor. Complete its bank release.
    @(negedge vif.clk);vif.front_act_rsp_valid=0;vif.front_desc_ready=0;
    vif.front_release_valid=1;vif.front_release_payload=release_tag;
    clocks();@(negedge vif.clk);vif.front_release_valid=0;clocks(3);
    expect_true(vif.front_frontend_idle===1'b1,"frontend idle before/after all ownership released");
  endtask
endclass
