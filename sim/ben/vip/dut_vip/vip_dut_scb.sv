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

`ifndef VIP_DUT_SCB__SV 
`define VIP_DUT_SCB__SV

class vip_dut_scb extends uvm_scoreboard ;

   `uvm_component_utils(vip_dut_scb)

   vip_dut_trx  oExpQue [$] ;
   vip_dut_trx  oTrExp ;
   vip_dut_trx  oTrAct ;
   uvm_blocking_get_port #(vip_dut_trx) pExpPort ;
   uvm_blocking_get_port #(vip_dut_trx) pActPort ;

   extern function new (string name = "vip_dut_scb", uvm_component parent = null);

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

function vip_dut_scb::new (string name = "vip_dut_scb", uvm_component parent = null);
   super.new(name,parent);
endfunction

function void vip_dut_scb::build_phase (uvm_phase phase);
   super.build_phase(phase);
   pExpPort = new("pExpPort",this);
   pActPort = new("pActPort",this);
endfunction

function void vip_dut_scb::connect_phase (uvm_phase phase);
   super.connect_phase(phase);
endfunction

function void vip_dut_scb::end_of_elaboration_phase (uvm_phase phase);
   super.end_of_elaboration_phase(phase);
endfunction

function void vip_dut_scb::start_of_simulation_phase(uvm_phase phase);
   super.start_of_simulation_phase(phase);
endfunction

task vip_dut_scb::run_phase (uvm_phase phase);
   super.run_phase(phase);
endtask

task vip_dut_scb::reset_phase (uvm_phase phase);
   super.reset_phase(phase);
endtask

task vip_dut_scb::configure_phase (uvm_phase phase);
   super.configure_phase(phase);
endtask

task vip_dut_scb::main_phase (uvm_phase phase);
   super.main_phase(phase);

   fork
      forever
      begin
         pExpPort.get(oTrExp);
         oExpQue.push_back(oTrExp);
      end
      forever
      begin
         pActPort.get(oTrAct);
      end
   join
endtask

task vip_dut_scb::shutdown_phase (uvm_phase phase);
   super.shutdown_phase(phase);
endtask

function void vip_dut_scb::extract_phase(uvm_phase phase);
   super.extract_phase(phase);
endfunction

function void vip_dut_scb::check_phase  (uvm_phase phase);
   super.check_phase(phase);
endfunction

function void vip_dut_scb::report_phase (uvm_phase phase);
   super.report_phase(phase);
endfunction

function void vip_dut_scb::final_phase  (uvm_phase phase);
   super.final_phase(phase);
endfunction


`endif
