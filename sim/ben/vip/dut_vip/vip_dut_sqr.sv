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

`ifndef VIP_DUT_SQR__SV 
`define VIP_DUT_SQR__SV

class vip_dut_sqr extends uvm_sequencer#(vip_dut_trx) ;

   `uvm_component_utils(vip_dut_sqr)
   vip_dut_agt oAgt ;

   extern function new (string name = "vip_dut_sqr", uvm_component parent = null);

   extern virtual function void build_phase              (uvm_phase phase);
   extern virtual function void connect_phase            (uvm_phase phase);
   extern virtual function void end_of_elaboration_phase (uvm_phase phase);
   extern virtual function void start_of_simulation_phase(uvm_phase phase);

   extern virtual task run_phase       (uvm_phase phase);
   extern virtual task reset_phase     (uvm_phase phase);
   extern virtual task configure_phase (uvm_phase phase);
   extern virtual task main_phase      (uvm_phase phase);
   extern virtual task shutdown_phase  (uvm_phase phase);

   extern virtual function void extract_phase(uvm_phase phase);
   extern virtual function void check_phase  (uvm_phase phase);
   extern virtual function void report_phase (uvm_phase phase);
   extern virtual function void final_phase  (uvm_phase phase);

endclass

function vip_dut_sqr::new (string name = "vip_dut_sqr", uvm_component parent = null);
   super.new(name,parent);
endfunction

function void vip_dut_sqr::build_phase (uvm_phase phase);
   super.build_phase(phase);
   if( !$cast(oAgt, this.get_parent()) )
   begin
      `uvm_fatal("","Failed to cast partent to oAgt");
   end
endfunction

function void vip_dut_sqr::connect_phase (uvm_phase phase);
   super.connect_phase(phase);
endfunction

function void vip_dut_sqr::end_of_elaboration_phase (uvm_phase phase);
   super.end_of_elaboration_phase(phase);
endfunction

function void vip_dut_sqr::start_of_simulation_phase(uvm_phase phase);
   super.start_of_simulation_phase(phase);
endfunction

task vip_dut_sqr::run_phase (uvm_phase phase);
   super.run_phase(phase);
endtask

task vip_dut_sqr::reset_phase (uvm_phase phase);
   super.reset_phase(phase);
endtask

task vip_dut_sqr::configure_phase (uvm_phase phase);
   super.configure_phase(phase);
endtask

task vip_dut_sqr::main_phase (uvm_phase phase);
   super.main_phase(phase);

//   forever
//   begin
//
//      vip_dut_trx oTx ;
//
//      seq_item_port.get_next_item(oTx) ;
//
//      seq_item_port.item_done();      
//
//   end

endtask

task vip_dut_sqr::shutdown_phase (uvm_phase phase);
   super.shutdown_phase(phase);
endtask

function void vip_dut_sqr::extract_phase(uvm_phase phase);
   super.extract_phase(phase);
endfunction

function void vip_dut_sqr::check_phase  (uvm_phase phase);
   super.check_phase(phase);
endfunction

function void vip_dut_sqr::report_phase (uvm_phase phase);
   super.report_phase(phase);
endfunction

function void vip_dut_sqr::final_phase  (uvm_phase phase);
   super.final_phase(phase);
endfunction


`endif
