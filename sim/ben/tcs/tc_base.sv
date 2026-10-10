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
//  Abstract :
//  
//
////////////////////////////////////////////////////////////////////////////////

typedef class tc_base ;

class tc_vsequencer extends uvm_sequencer ;
   `uvm_component_utils(tc_vsequencer)
   
   function new(string name,uvm_component parent);
      super.new(name,parent);
   endfunction


endclass

class tc_vsequence extends uvm_sequence ;
   `uvm_object_utils(tc_vsequence)
   `uvm_declare_p_sequencer(tc_vsequencer)
   
   tc_base oTest ;
   tb_env   oEnv ;

   vip_dut_trx oDutTx ;

   virtual function void build_phase(uvm_phase phase);
   endfunction

   virtual task pre_body();
      $cast(oTest,p_sequencer.get_parent()) ;
      oEnv = oTest.oEnv ;
      starting_phase.raise_objection(this);
   endtask

   virtual task body();

   endtask

   virtual task post_body();
      starting_phase.drop_objection(this);
   endtask

endclass

class tc_base extends uvm_test ;

   `uvm_component_utils(tc_base)

   tb_env         oEnv ;
   tc_vsequencer  oVSqr ;
   clk_vip_cfg    oClkCfg_1G   ;
   rst_vip_cfg    oRstCfg_1G   ;
   clk_vip_cfg    oClkCfg_200M ;
   rst_vip_cfg    oRstCfg_200M ;
   function new(string name, uvm_component parent);

      super.new(name,parent);

   endfunction : new

   virtual function void build_phase(uvm_phase phase);

      super.build_phase(phase);
      oEnv = tb_env::type_id::create("oEnv",this);
      oVSqr = tc_vsequencer::type_id::create("oVSqr",this);

      //Clock period 1ns
      oClkCfg_1G = new();
      oClkCfg_1G.set_period(6.25);
      oClkCfg_1G.set_inputdelay(5);

      //Clock period 1ns
      oClkCfg_200M = new();
      oClkCfg_200M.set_period(50);
      //Active period 645ns
      oRstCfg_1G = new(645);

      //Active period 899ns
      oRstCfg_200M = new(884);
      //Configure clock's period to 1ns
      uvm_config_db#(clk_vip_cfg)::set(this,"oEnv.oClk_1G","oCfg",oClkCfg_1G);

      //Configure reset width to 2000ns
      uvm_config_db#(rst_vip_cfg)::set(this,"oEnv.oRst_1G","oCfg",oRstCfg_1G);

      //Configure clock's period to 5ns
      uvm_config_db#(clk_vip_cfg)::set(this,"oEnv.oClk_200M","oCfg",oClkCfg_200M);

      //Configure reset width to 2000ns
      uvm_config_db#(rst_vip_cfg)::set(this,"oEnv.oRst_200M","oCfg",oRstCfg_200M);
   endfunction : build_phase

   virtual function void connect_phase(uvm_phase phase);

      super.connect_phase(phase);

   endfunction

   virtual task run_phase(uvm_phase phase);

      super.run_phase(phase);

   endtask: run_phase

   virtual task main_phase(uvm_phase phase);

      super.main_phase(phase);

   endtask : main_phase

endclass : tc_base
