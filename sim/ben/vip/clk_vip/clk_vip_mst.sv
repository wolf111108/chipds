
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

class clk_vip_mst extends uvm_component ;

   `uvm_component_utils(clk_vip_mst)

   clk_vip_vif    ifClk ;
   clk_vip_lib    oLib  ;
   clk_vip_cfg    oCfg ;

   int iPeriod     = 0 ; //ns
   int iFrequency  = 0 ; //Hz

   function new(string name, uvm_component parent);

      super.new(name,parent);

   endfunction

   function void build_phase(uvm_phase phase);
      
      super.build_phase(phase);

      if( !uvm_config_db#(clk_vip_vif)::get(this,"","ifClk",ifClk) )
         `uvm_fatal("","Must set interface for ifCLK of clk_vip_mst")

      void'( uvm_config_db#(clk_vip_cfg)::get(this,"","oCfg",oCfg) );

      oLib = new(ifClk, oCfg);

      `uvm_info("",oLib.strMsg,UVM_LOW);

   endfunction

   virtual task run_phase(uvm_phase phase);
      
      oLib.run() ;

   endtask

endclass
