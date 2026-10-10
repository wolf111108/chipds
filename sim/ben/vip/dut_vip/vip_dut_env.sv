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

`ifndef VIP_DUT_ENV__SV 
`define VIP_DUT_ENV__SV

class vip_dut_env extends uvm_env ;

   `uvm_component_utils(vip_dut_env)

   vip_dut_scb  oScb ;
   vip_dut_mdl  oMdl ;
   vip_dut_agt  oAgt ;

   uvm_tlm_analysis_fifo #(vip_dut_trx) mon2scb_fifo ;
   uvm_tlm_analysis_fifo #(vip_dut_trx) mdl2scb_fifo ;

   extern function new (string name = "vip_dut_env", uvm_component parent = null);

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

function vip_dut_env::new (string name = "vip_dut_env", uvm_component parent = null);
   super.new(name,parent);
endfunction

function void vip_dut_env::build_phase (uvm_phase phase);
   super.build_phase(phase);

   oScb = vip_dut_scb::type_id::create("oScb",this);
   oMdl = vip_dut_mdl::type_id::create("oMdl",this);
   oAgt = vip_dut_agt::type_id::create("oAgt",this);

   mon2scb_fifo = new("mon2scb_fifo",this);
   mdl2scb_fifo = new("mdl2scb_fifo",this);
endfunction

function void vip_dut_env::connect_phase (uvm_phase phase);
   super.connect_phase(phase);
   oMdl.pExpPort.connect(mdl2scb_fifo.analysis_export);
   oScb.pExpPort.connect(mdl2scb_fifo.blocking_get_export);

   oAgt.pActPort.connect(mon2scb_fifo.analysis_export);
   oScb.pActPort.connect(mon2scb_fifo.blocking_get_export);
endfunction

function void vip_dut_env::end_of_elaboration_phase (uvm_phase phase);
   super.end_of_elaboration_phase(phase);
endfunction

function void vip_dut_env::start_of_simulation_phase(uvm_phase phase);
   super.start_of_simulation_phase(phase);
endfunction

task vip_dut_env::run_phase (uvm_phase phase);
   super.run_phase(phase);
endtask

task vip_dut_env::reset_phase (uvm_phase phase);
   super.reset_phase(phase);
endtask

task vip_dut_env::configure_phase (uvm_phase phase);
   super.configure_phase(phase);
endtask

task vip_dut_env::main_phase (uvm_phase phase);
   super.main_phase(phase);
endtask

task vip_dut_env::shutdown_phase (uvm_phase phase);
   super.shutdown_phase(phase);
endtask

function void vip_dut_env::extract_phase(uvm_phase phase);
   super.extract_phase(phase);
endfunction

function void vip_dut_env::check_phase  (uvm_phase phase);
   super.check_phase(phase);
endfunction

function void vip_dut_env::report_phase (uvm_phase phase);
   super.report_phase(phase);
endfunction

function void vip_dut_env::final_phase  (uvm_phase phase);
   super.final_phase(phase);
endfunction


`endif
