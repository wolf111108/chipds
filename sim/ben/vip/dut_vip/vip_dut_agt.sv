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

`ifndef VIP_DUT_AGT__SV 
`define VIP_DUT_AGT__SV

class vip_dut_agt extends uvm_agent ;

   `uvm_component_utils(vip_dut_agt)

   vip_dut_vif       ifVIP ;
   vip_dut_mon_vif   ifMon ;
   vip_dut_sqr oSqr ;
   vip_dut_drv oDrv ;
   vip_dut_mon oMon ;
   vip_dut_lib oLib ;

   uvm_analysis_port#(vip_dut_trx) pActPort ;

   extern function new (string name = "vip_dut_agt", uvm_component parent = null);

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

function vip_dut_agt::new (string name = "vip_dut_agt", uvm_component parent = null);
   super.new(name,parent);
endfunction

function void vip_dut_agt::build_phase (uvm_phase phase);
   super.build_phase(phase);

   pActPort = new("pActPort",this);

   if(is_active == UVM_ACTIVE)
   begin
      oSqr = vip_dut_sqr::type_id::create("oSqr",this);
      oDrv = vip_dut_drv::type_id::create("oDrv",this);
   end

   oMon = vip_dut_mon::type_id::create("oMon",this);


   if(!uvm_config_db#(vip_dut_vif)::get(this,"","ifVIP",ifVIP))
   begin
      `uvm_fatal("","No interface instance for vip_dut_vif!");
   end
   else
   begin
      oLib = new("oLib",ifVIP) ;
   end

   if(!uvm_config_db#(vip_dut_mon_vif)::get(this,"","ifMon",ifMon))
   begin
      `uvm_fatal("","No interface instance for vip_dut_mon_vif !");
   end

endfunction

function void vip_dut_agt::connect_phase (uvm_phase phase);
   super.connect_phase(phase);
   
   if(is_active == UVM_ACTIVE)
   begin
      oDrv.seq_item_port.connect(oSqr.seq_item_export);
   end

endfunction

function void vip_dut_agt::end_of_elaboration_phase (uvm_phase phase);
   super.end_of_elaboration_phase(phase);
endfunction

function void vip_dut_agt::start_of_simulation_phase(uvm_phase phase);
   super.start_of_simulation_phase(phase);
endfunction

task vip_dut_agt::run_phase (uvm_phase phase);
   super.run_phase(phase);
endtask

task vip_dut_agt::reset_phase (uvm_phase phase);
   super.reset_phase(phase);
endtask

task vip_dut_agt::configure_phase (uvm_phase phase);
   super.configure_phase(phase);
endtask

task vip_dut_agt::main_phase (uvm_phase phase);
   super.main_phase(phase);
endtask

task vip_dut_agt::shutdown_phase (uvm_phase phase);
   super.shutdown_phase(phase);
endtask

function void vip_dut_agt::extract_phase(uvm_phase phase);
   super.extract_phase(phase);
endfunction

function void vip_dut_agt::check_phase  (uvm_phase phase);
   super.check_phase(phase);
endfunction

function void vip_dut_agt::report_phase (uvm_phase phase);
   super.report_phase(phase);
endfunction

function void vip_dut_agt::final_phase  (uvm_phase phase);
   super.final_phase(phase);
endfunction


`endif
