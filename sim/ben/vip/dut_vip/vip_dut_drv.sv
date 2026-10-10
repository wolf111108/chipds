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

`ifndef VIP_DUT_DRV__SV 
`define VIP_DUT_DRV__SV

class vip_dut_drv extends uvm_driver#(vip_dut_trx) ;

   `uvm_component_utils(vip_dut_drv)
   vip_dut_agt oAgt ;
   vip_dut_vif ifVIP ;

   extern function new (string name = "vip_dut_drv", uvm_component parent = null);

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

function vip_dut_drv::new (string name = "vip_dut_drv", uvm_component parent = null);
   super.new(name,parent);
endfunction

function void vip_dut_drv::build_phase (uvm_phase phase);
   super.build_phase(phase);
   if( !$cast(oAgt, this.get_parent()) )
   begin
      `uvm_fatal("","Failed to cast partent to oAgt");
   end
   else
   begin
      ifVIP = oAgt.ifVIP ;
   end
endfunction

function void vip_dut_drv::connect_phase (uvm_phase phase);
   super.connect_phase(phase);
endfunction

function void vip_dut_drv::end_of_elaboration_phase (uvm_phase phase);
   super.end_of_elaboration_phase(phase);
endfunction

function void vip_dut_drv::start_of_simulation_phase(uvm_phase phase);
   super.start_of_simulation_phase(phase);
endfunction

task vip_dut_drv::run_phase (uvm_phase phase);
   super.run_phase(phase);
endtask

task vip_dut_drv::reset_phase (uvm_phase phase);
   super.reset_phase(phase);
endtask

task vip_dut_drv::configure_phase (uvm_phase phase);
   super.configure_phase(phase);
endtask

task vip_dut_drv::main_phase (uvm_phase phase);

   int   iInputMemAddr  ;
   int   iWeightMemAddr ;
   int   iMaxMemSize    ;

   super.main_phase(phase);

   forever
   begin

      vip_dut_trx oTx ;

      seq_item_port.get_next_item(oTx) ;

      case( oTx.eRndOp)
      vip_dut_trx::OP_WRITE :
      begin
         bit [35:0] bConfigReg ;

         bConfigReg = oTx.cfg_reg() ;
         `uvm_info("",$sformatf("op write"),UVM_LOW);

         oTx.print();

         @(ifVIP.mck) ;
         ifVIP.mck.bEnable       <= 1'H1 ;

         @(ifVIP.mck) ;
         for(int i=0;i<36;i++)
         begin
            ifVIP.mck.bConfigValid <= 1'H1 ;
            ifVIP.mck.bConfigValue <= bConfigReg[35-i] ;  
            @(ifVIP.mck.config_ack);
            @(ifVIP.mck);
            ifVIP.mck.bConfigValid <= 1'H0 ;
            @(ifVIP.mck); 
         end

         ifVIP.mck.bConfigValid  <= 1'H0 ;
/*
         if( (oTx.iRndWeightMem.size ) >  (oTx.iRndInputMem.size ) )
            iMaxMemSize = oTx.iRndWeightMem.size ;
         else
            iMaxMemSize = oTx.iRndInputMem.size ;
*/
         for(int i=0;i<oTx.iRndWeightMem.size*2;i++) begin
			@(ifVIP.mck);
			ifVIP.bSramInputEn  <= 1'H1;
				if( iWeightMemAddr < oTx.iRndWeightMem.size ) begin
		           if( i[0] )
		           begin
		              ifVIP.bWeightSramInitData  <= oTx.iRndWeightMem[iWeightMemAddr][31:16] ;
		              iWeightMemAddr++ ;
		           end
		           else
		           begin
		              ifVIP.bWeightSramInitData  <= oTx.iRndWeightMem[iWeightMemAddr][15:0] ;
		           end
		        end
		        else begin
		           ifVIP.bWeightSramInitData  <= '0 ;
		        end
			end
		
        @(ifVIP.mck);
		ifVIP.bSramInputEn  <= 1'H0;
 
		for(int i=0;i<oTx.iRndInputMem.size*2;i++) begin
            @(ifVIP.mck);
	    	ifVIP.bSramInputEn  <= 1'H1;

            if( iInputMemAddr < oTx.iRndInputMem.size )
            begin
               if( i[0] )
               begin
                  ifVIP.bInputSramInitData   <= oTx.iRndInputMem[iInputMemAddr][31:16] ;
                  iInputMemAddr++ ;
               end
               else
               begin
                  ifVIP.bInputSramInitData   <= oTx.iRndInputMem[iInputMemAddr][15:0] ;
               end
            end
            else
            begin
               ifVIP.bInputSramInitData   <= '0 ; 
            end
		 end
            

         @(ifVIP.mck);
         ifVIP.bSramInputEn  <= 1'H0;


         repeat(100)
         begin
            @(ifVIP.mck);
         end
      end
      endcase

      seq_item_port.item_done();      

   end

endtask

task vip_dut_drv::shutdown_phase (uvm_phase phase);
   super.shutdown_phase(phase);
endtask

function void vip_dut_drv::extract_phase(uvm_phase phase);
   super.extract_phase(phase);
endfunction

function void vip_dut_drv::check_phase  (uvm_phase phase);
   super.check_phase(phase);
endfunction

function void vip_dut_drv::report_phase (uvm_phase phase);
   super.report_phase(phase);
endfunction

function void vip_dut_drv::final_phase  (uvm_phase phase);
   super.final_phase(phase);
endfunction


`endif
