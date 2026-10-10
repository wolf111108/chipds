
////////////////////////////////////////////////////////////////////////////////
// 
//------------------------------------------------------------------------------
//  This confidential and proprietary software may be used only as authorized
//  by a licensing agreement from Ewave Technology Inc.
//  In the event of publication, the following notice is applicable :
//
//  (C) COPYRIGHT 2018 eWave TECHNOLOGY INC.
//  ALL RIGHTS RESERVED
//
//  The entire notice above must be reproduced on all authorized copies.
//------------------------------------------------------------------------------
//
// Project  : Payonis
// Arthur   : gxli
// Abstract : UVM Env top
//  
//
////////////////////////////////////////////////////////////////////////////////
import vip_dut_pkg::* ;

class tb_env extends uvm_env ;

   `uvm_component_utils(tb_env)

   clk_vip_mst  oClk_1G ;
   rst_vip_mst  oRst_1G ;
   clk_vip_mst  oClk_200M ;
   rst_vip_mst  oRst_200M ;
   vip_dut_env  oDutEnv ;

   function new(string name, uvm_component parent);

      super.new(name,parent);

   endfunction

   virtual function void build_phase(uvm_phase phase);

      super.build_phase(phase);

      oClk_1G = clk_vip_mst::type_id::create("oClk_1G",this);
      oRst_1G = rst_vip_mst::type_id::create("oRst_1G",this);
      oClk_200M = clk_vip_mst::type_id::create("oClk_200M",this);
      oRst_200M = rst_vip_mst::type_id::create("oRst_200M",this);
      
      oDutEnv = vip_dut_env::type_id::create("oDutEnv",this);

      uvm_config_db#(clk_vip_vif)::set(this,"oClk_1G","ifClk",tb.sys_clk_1G);
      uvm_config_db#(rst_vip_vif)::set(this,"oRst_1G","ifRst",tb.sys_rst_1G);
      uvm_config_db#(clk_vip_vif)::set(this,"oClk_200M","ifClk",tb.sys_clk_200M);
      uvm_config_db#(rst_vip_vif)::set(this,"oRst_200M","ifRst",tb.sys_rst_200M);
      uvm_config_db#(vip_dut_vif)::set(this,"oDutEnv.oAgt","ifVIP",tb.dut_if);
      uvm_config_db#(vip_dut_mon_vif)::set(this,"oDutEnv.oAgt","ifMon",tb.dut_mon_if);

   endfunction : build_phase

   virtual function void connect_phase(uvm_phase phase);

      super.connect_phase(phase);

   endfunction : connect_phase

   virtual task reset_phase(uvm_phase phase);
      super.reset_phase(phase);
	
   endtask

   virtual task run_phase(uvm_phase phase);
      super.run_phase(phase);
   endtask

endclass : tb_env

