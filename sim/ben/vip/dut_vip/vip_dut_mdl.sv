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

`ifndef VIP_DUT_MDL__SV 
`define VIP_DUT_MDL__SV

class vip_dut_mdl extends uvm_component ;

   `uvm_component_utils(vip_dut_mdl)

   uvm_analysis_port#(vip_dut_trx) pExpPort ;   

   extern function new (string name = "vip_dut_mdl", uvm_component parent = null);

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

function vip_dut_mdl::new (string name = "vip_dut_mdl", uvm_component parent = null);
   super.new(name,parent);
endfunction

function void vip_dut_mdl::build_phase (uvm_phase phase);
   super.build_phase(phase);

   pExpPort = new("pExpPort",this);
endfunction

function void vip_dut_mdl::connect_phase (uvm_phase phase);
   super.connect_phase(phase);
endfunction

function void vip_dut_mdl::end_of_elaboration_phase (uvm_phase phase);
   super.end_of_elaboration_phase(phase);
endfunction

function void vip_dut_mdl::start_of_simulation_phase(uvm_phase phase);
   super.start_of_simulation_phase(phase);
endfunction

task vip_dut_mdl::run_phase (uvm_phase phase);
   super.run_phase(phase);
endtask

task vip_dut_mdl::reset_phase (uvm_phase phase);
   super.reset_phase(phase);
endtask

task vip_dut_mdl::configure_phase (uvm_phase phase);
   super.configure_phase(phase);
endtask

task vip_dut_mdl::main_phase (uvm_phase phase);
   super.main_phase(phase);
endtask

task vip_dut_mdl::shutdown_phase (uvm_phase phase);
   super.shutdown_phase(phase);
endtask

function void vip_dut_mdl::extract_phase(uvm_phase phase);
   super.extract_phase(phase);
endfunction

function void vip_dut_mdl::check_phase  (uvm_phase phase);
   super.check_phase(phase);
endfunction

function void vip_dut_mdl::report_phase (uvm_phase phase);
   super.report_phase(phase);
endfunction

function void vip_dut_mdl::final_phase  (uvm_phase phase);
   super.final_phase(phase);
endfunction


`endif
