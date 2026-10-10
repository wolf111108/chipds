////////////////////////////////////////////////////////////////////////////////
// 
//------------------------------------------------------------------------------
//  This confidential and proprietary software may be used only as authorized
//  by a licensing agreement from eWave Technology Inc.
//  In the event of publication, the following notice is applicable :
//
//  (C) COPYRIGHT 2020 eWave TECHNOLOGY INC.
//  ALL RIGHTS RESERVED
//
//  The entire notice above must be reproduced on all authorized copies.
//------------------------------------------------------------------------------
//
//  Abstract :
//  
//
////////////////////////////////////////////////////////////////////////////////

`ifndef VIP_DUT_SEQ__SV 
`define VIP_DUT_SEQ__SV

class vip_dut_seq extends uvm_sequence#(vip_dut_trx) ;

   `uvm_object_utils(vip_dut_seq)

   vip_dut_trx oTr ;

   function new (string name = "vip_dut_seq");
      super.new(name);
   endfunction

   virtual task body ();
   
   endtask

   virtual task task0 () ;
      `uvm_do_with(oTr, {

         oTr.iAddr   == 32'H0 ;
         oTr.iData   == 32'H0 ;

      })
   endtask

endclass

`endif
