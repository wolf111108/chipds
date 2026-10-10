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

class rst_vip_mst extends uvm_component ;

   `uvm_component_utils(rst_vip_mst)

   rst_vip_vif    ifRst ;
   rst_vip_cfg    oCfg  ;
   rst_vip_lib    oLib  ;

   function new(string name, uvm_component parent);

      super.new(name,parent);

   endfunction

   function void build_phase(uvm_phase phase);

      super.build_phase(phase);

      if( !uvm_config_db#(rst_vip_vif)::get(this,"","ifRst",ifRst) )
         `uvm_fatal("","Must set interface for ifRst of rst_vip_mst")

      if( !uvm_config_db#(rst_vip_cfg)::get(this,"","oCfg",oCfg) )
      begin
         `uvm_warning("", "No Reset Configuration , default value is used!");
         oCfg = new() ;
      end

      oLib = new(ifRst, oCfg) ;

   endfunction

   virtual task reset_phase(uvm_phase phase);

      phase.raise_objection(this);

      oLib.reset() ;

      phase.drop_objection(this);

   endtask

endclass

