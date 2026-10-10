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

`ifndef VIP_DUT_MON__SV 
`define VIP_DUT_MON__SV

class vip_dut_mon extends uvm_monitor ;

   `uvm_component_utils(vip_dut_mon)
   vip_dut_agt oAgt ;
   vip_dut_vif       ifVIP ;
   vip_dut_mon_vif   ifMon ;
   bit bITSBCheckEnable ;
   bit bDSEECheckEnable ;
   bit bDAACheckEnable  ;

   extern function new (string name = "vip_dut_mon", uvm_component parent = null);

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

function vip_dut_mon::new (string name = "vip_dut_mon", uvm_component parent = null);
   super.new(name,parent);
   bITSBCheckEnable = 0 ;
   bDSEECheckEnable = 1 ;
   bDAACheckEnable = 1 ;
endfunction

function void vip_dut_mon::build_phase (uvm_phase phase);
   super.build_phase(phase);
   if( !$cast(oAgt, this.get_parent()) )
   begin
      `uvm_fatal("","Failed to cast partent to oAgt");
   end
   else
   begin
      ifVIP = oAgt.ifVIP ;
      ifMon = oAgt.ifMon ;
   end
endfunction

function void vip_dut_mon::connect_phase (uvm_phase phase);
   super.connect_phase(phase);
endfunction

function void vip_dut_mon::end_of_elaboration_phase (uvm_phase phase);
   super.end_of_elaboration_phase(phase);
endfunction

function void vip_dut_mon::start_of_simulation_phase(uvm_phase phase);
   super.start_of_simulation_phase(phase);
endfunction

task vip_dut_mon::run_phase (uvm_phase phase);
   super.run_phase(phase);
endtask

task vip_dut_mon::reset_phase (uvm_phase phase);
   super.reset_phase(phase);
endtask

task vip_dut_mon::configure_phase (uvm_phase phase);
   super.configure_phase(phase);
endtask

task vip_dut_mon::main_phase (uvm_phase phase);

   int unsigned uiITSBPtr          ;
   int unsigned check_number       ;
   int unsigned check_significance ;
   int unsigned check_input_seg    ;

   int unsigned monitored_EDA;
   int unsigned i;
   int Effective_addr [16];
   super.main_phase(phase);

   if(   bITSBCheckEnable  |
         bDSEECheckEnable  |
         bDAACheckEnable
      )
   begin
      rm_main();
   end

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

   //------------------------------------------------------------------------------
   // Check ITSB0_p0 & ITSB1_p0 ITS_from_SRAM
   //------------------------------------------------------------------------------
   uiITSBPtr = 0 ;
   check_number = 0 ;
   check_significance = 5 ;
   check_input_seg = 36 ;
   monitored_EDA = 0;

    fork
    if( bITSBCheckEnable ) begin
    `uvm_info("","Enable checking ITSB",UVM_LOW);
        forever
        begin
             @(ifMon.pck);
             if( ifMon.pck.ITSB1_p0_ITSB_load )
             begin
                    if( ifMon.pck.ITSB1_p0_ITS_from_SRAM != rm_get_itsb_exp( uiITSBPtr ) )
                    begin
                       `uvm_error("",$sformatf("ITSB1_p0_ITS_from_SRAM = %x , expect = %x @%0d",
                       ifMon.pck.ITSB1_p0_ITS_from_SRAM,rm_get_itsb_exp( uiITSBPtr ),uiITSBPtr ) )
                    end
                    uiITSBPtr++ ; 
             end
             if( ifMon.pck.ITSB0_p0_ITSB_load )
             begin
                if( ifMon.pck.ITSB0_p0_ITS_from_SRAM != rm_get_itsb_exp( uiITSBPtr ) )
                begin
                   `uvm_error("",$sformatf("ITSB0_p0_ITS_from_SRAM = %x , expect = %x @%0d",
                   ifMon.pck.ITSB0_p0_ITS_from_SRAM,rm_get_itsb_exp( uiITSBPtr ),uiITSBPtr ) )
                end
                uiITSBPtr++ ; 
             end
        end
    end

    if( bDSEECheckEnable ) begin
      forever
      begin
         @(ifMon.pck);

         if( ifMon.pck.input_token_addr == (5-check_significance)*48 + check_input_seg )
            if( ifMon.pck.ITSB1_p0_ITSB_load )
            begin
            `uvm_info("","D_reg is",UVM_LOW)
            `uvm_info("",$sformatf("%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ", 
                    ifMon.pck.D_reg[0], ifMon.pck.D_reg[1], ifMon.pck.D_reg[2], ifMon.pck.D_reg[3], ifMon.pck.D_reg[4], ifMon.pck.D_reg[5], ifMon.pck.D_reg[6], ifMon.pck.D_reg[7], 
                    ifMon.pck.D_reg[8], ifMon.pck.D_reg[9], ifMon.pck.D_reg[10], ifMon.pck.D_reg[11], ifMon.pck.D_reg[12], ifMon.pck.D_reg[13], ifMon.pck.D_reg[14], ifMon.pck.D_reg[15] ), UVM_LOW)
                check_number++;
            //if(check_number==10) $stop;
            end


        if( ifMon.pck.input_token_addr == (5-check_significance)*48 + check_input_seg ) 
            if( ifMon.pck.ITSB0_p0_ITSB_load )
            begin
            `uvm_info("","D_reg is",UVM_LOW)
            `uvm_info("",$sformatf("%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ,%x ", 
                    ifMon.pck.D_reg[0], ifMon.pck.D_reg[1], ifMon.pck.D_reg[2], ifMon.pck.D_reg[3], ifMon.pck.D_reg[4], ifMon.pck.D_reg[5], ifMon.pck.D_reg[6], ifMon.pck.D_reg[7], 
                    ifMon.pck.D_reg[8], ifMon.pck.D_reg[9], ifMon.pck.D_reg[10], ifMon.pck.D_reg[11], ifMon.pck.D_reg[12], ifMon.pck.D_reg[13], ifMon.pck.D_reg[14], ifMon.pck.D_reg[15] ), UVM_LOW)
                check_number++;
            //if(check_number==10) $stop;
            end

        if( ifMon.pck.input_token_addr == (5-check_significance)*48 + check_input_seg )  begin
            if( ifMon.pck.ITSB1_p0_ITSB_load )  fork
                begin
                `uvm_info("",$sformatf("check_significance = %d", check_significance), UVM_LOW)
                `uvm_info("",$sformatf("check_input_seg = %d", check_input_seg), UVM_LOW)
                `uvm_info("",$sformatf("input_token_addr = %d", ifMon.pck.input_token_addr), UVM_LOW)
                @(ifMon.pck);
                `uvm_info("","Zero_counter_1 is",UVM_LOW)
                `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        ifMon.pck.Zero_counter_1[0*4+:4], ifMon.pck.Zero_counter_1[1*4+:4], ifMon.pck.Zero_counter_1[2*4+:4], ifMon.pck.Zero_counter_1[3*4+:4], 
                        ifMon.pck.Zero_counter_1[4*4+:4], ifMon.pck.Zero_counter_1[5*4+:4], ifMon.pck.Zero_counter_1[6*4+:4], ifMon.pck.Zero_counter_1[7*4+:4], 
                        ifMon.pck.Zero_counter_1[8*4+:4], ifMon.pck.Zero_counter_1[9*4+:4], ifMon.pck.Zero_counter_1[10*4+:4], ifMon.pck.Zero_counter_1[11*4+:4], 
                        ifMon.pck.Zero_counter_1[12*4+:4], ifMon.pck.Zero_counter_1[13*4+:4], ifMon.pck.Zero_counter_1[14*4+:4] ), UVM_LOW)
                
                end

                begin
                    @(ifMon.pck.ITSB1_compute_finish);
                    //@(ifMon.pck);
                    `uvm_info("",$sformatf("EDN1 is %d", ifMon.pck.EDN1 ), UVM_LOW)
                    monitored_EDA = ifMon.pck.EDN1;
                end

                begin
                    @(ifMon.pck.EDA_FIFO_loading1);
                    //@(ifMon.pck);
                    `uvm_info("","Effective_addr_layer1 is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        ifMon.pck.AR1_effective_addr_layer1[0*4+:4], ifMon.pck.AR1_effective_addr_layer1[1*4+:4], ifMon.pck.AR1_effective_addr_layer1[2*4+:4], ifMon.pck.AR1_effective_addr_layer1[3*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer1[4*4+:4], ifMon.pck.AR1_effective_addr_layer1[5*4+:4], ifMon.pck.AR1_effective_addr_layer1[6*4+:4], ifMon.pck.AR1_effective_addr_layer1[7*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer1[8*4+:4], ifMon.pck.AR1_effective_addr_layer1[9*4+:4], ifMon.pck.AR1_effective_addr_layer1[10*4+:4], ifMon.pck.AR1_effective_addr_layer1[11*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer1[12*4+:4], ifMon.pck.AR1_effective_addr_layer1[13*4+:4], ifMon.pck.AR1_effective_addr_layer1[14*4+:4], ifMon.pck.AR1_effective_addr_layer1[15*4+:4] ),
                        UVM_LOW)
                    `uvm_info("","Effective_addr_layer2 is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        ifMon.pck.AR1_effective_addr_layer2[0*4+:4], ifMon.pck.AR1_effective_addr_layer2[1*4+:4], ifMon.pck.AR1_effective_addr_layer2[2*4+:4], ifMon.pck.AR1_effective_addr_layer2[3*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer2[4*4+:4], ifMon.pck.AR1_effective_addr_layer2[5*4+:4], ifMon.pck.AR1_effective_addr_layer2[6*4+:4], ifMon.pck.AR1_effective_addr_layer2[7*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer2[8*4+:4], ifMon.pck.AR1_effective_addr_layer2[9*4+:4], ifMon.pck.AR1_effective_addr_layer2[10*4+:4], ifMon.pck.AR1_effective_addr_layer2[11*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer2[12*4+:4], ifMon.pck.AR1_effective_addr_layer2[13*4+:4], ifMon.pck.AR1_effective_addr_layer2[14*4+:4], ifMon.pck.AR1_effective_addr_layer2[15*4+:4] ),
                        UVM_LOW)
                    `uvm_info("","Effective_addr_layer3 is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        ifMon.pck.AR1_effective_addr_layer3[0*4+:4], ifMon.pck.AR1_effective_addr_layer3[1*4+:4], ifMon.pck.AR1_effective_addr_layer3[2*4+:4], ifMon.pck.AR1_effective_addr_layer3[3*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer3[4*4+:4], ifMon.pck.AR1_effective_addr_layer3[5*4+:4], ifMon.pck.AR1_effective_addr_layer3[6*4+:4], ifMon.pck.AR1_effective_addr_layer3[7*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer3[8*4+:4], ifMon.pck.AR1_effective_addr_layer3[9*4+:4], ifMon.pck.AR1_effective_addr_layer3[10*4+:4], ifMon.pck.AR1_effective_addr_layer3[11*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer3[12*4+:4], ifMon.pck.AR1_effective_addr_layer3[13*4+:4], ifMon.pck.AR1_effective_addr_layer3[14*4+:4], ifMon.pck.AR1_effective_addr_layer3[15*4+:4] ),
                        UVM_LOW)
                    `uvm_info("","Effective_addr_layer4 is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        ifMon.pck.AR1_effective_addr_layer4[0*4+:4], ifMon.pck.AR1_effective_addr_layer4[1*4+:4], ifMon.pck.AR1_effective_addr_layer4[2*4+:4], ifMon.pck.AR1_effective_addr_layer4[3*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer4[4*4+:4], ifMon.pck.AR1_effective_addr_layer4[5*4+:4], ifMon.pck.AR1_effective_addr_layer4[6*4+:4], ifMon.pck.AR1_effective_addr_layer4[7*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer4[8*4+:4], ifMon.pck.AR1_effective_addr_layer4[9*4+:4], ifMon.pck.AR1_effective_addr_layer4[10*4+:4], ifMon.pck.AR1_effective_addr_layer4[11*4+:4], 
                        ifMon.pck.AR1_effective_addr_layer4[12*4+:4], ifMon.pck.AR1_effective_addr_layer4[13*4+:4], ifMon.pck.AR1_effective_addr_layer4[14*4+:4], ifMon.pck.AR1_effective_addr_layer4[15*4+:4] ),
                        UVM_LOW)

                    for(i=0; i<16; i++) begin
                        Effective_addr[i] = 0;
                    end
                    for(i=0; i<monitored_EDA; i++) begin
                        Effective_addr[i] = ifMon.pck.AR1_effective_addr_layer4[i*4+:4];
                    end

                    `uvm_info("","Effective_addr is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        Effective_addr[0], Effective_addr[1], Effective_addr[2], Effective_addr[3], 
                        Effective_addr[4], Effective_addr[5], Effective_addr[6], Effective_addr[7], 
                        Effective_addr[8], Effective_addr[9], Effective_addr[10], Effective_addr[11], 
                        Effective_addr[12], Effective_addr[13], Effective_addr[14], Effective_addr[15]), 
                        UVM_LOW)
                end
            join

            if( ifMon.pck.ITSB0_p0_ITSB_load )  fork
                begin
                @(ifMon.pck);
                `uvm_info("","Zero_counter_0 is",UVM_LOW)
                `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d", 
                        ifMon.pck.Zero_counter_0[0*4+:4], ifMon.pck.Zero_counter_0[1*4+:4], ifMon.pck.Zero_counter_0[2*4+:4], ifMon.pck.Zero_counter_0[3*4+:4], 
                        ifMon.pck.Zero_counter_0[4*4+:4], ifMon.pck.Zero_counter_0[5*4+:4], ifMon.pck.Zero_counter_0[6*4+:4], ifMon.pck.Zero_counter_0[7*4+:4], 
                        ifMon.pck.Zero_counter_0[8*4+:4], ifMon.pck.Zero_counter_0[9*4+:4], ifMon.pck.Zero_counter_0[10*4+:4], ifMon.pck.Zero_counter_0[11*4+:4], 
                        ifMon.pck.Zero_counter_0[12*4+:4], ifMon.pck.Zero_counter_0[13*4+:4], ifMon.pck.Zero_counter_0[14*4+:4]), UVM_LOW)
                
                end

                begin
                    @(ifMon.pck.ITSB0_compute_finish);
                    //@(ifMon.pck);
                    `uvm_info("",$sformatf("EDN0 is %d", ifMon.pck.EDN0 ), UVM_LOW)
                    monitored_EDA = ifMon.pck.EDN0;
                end

                begin
                    @(ifMon.pck.EDA_FIFO_loading0);
                    //@(ifMon.pck);
                    `uvm_info("","Effective_addr_layer1 is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        ifMon.pck.AR0_effective_addr_layer1[0*4+:4], ifMon.pck.AR0_effective_addr_layer1[1*4+:4], ifMon.pck.AR0_effective_addr_layer1[2*4+:4], ifMon.pck.AR0_effective_addr_layer1[3*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer1[4*4+:4], ifMon.pck.AR0_effective_addr_layer1[5*4+:4], ifMon.pck.AR0_effective_addr_layer1[6*4+:4], ifMon.pck.AR0_effective_addr_layer1[7*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer1[8*4+:4], ifMon.pck.AR0_effective_addr_layer1[9*4+:4], ifMon.pck.AR0_effective_addr_layer1[10*4+:4], ifMon.pck.AR0_effective_addr_layer1[11*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer1[12*4+:4], ifMon.pck.AR0_effective_addr_layer1[13*4+:4], ifMon.pck.AR0_effective_addr_layer1[14*4+:4], ifMon.pck.AR0_effective_addr_layer1[15*4+:4] ),
                        UVM_LOW)
                    `uvm_info("","Effective_addr_layer2 is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        ifMon.pck.AR0_effective_addr_layer2[0*4+:4], ifMon.pck.AR0_effective_addr_layer2[1*4+:4], ifMon.pck.AR0_effective_addr_layer2[2*4+:4], ifMon.pck.AR0_effective_addr_layer2[3*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer2[4*4+:4], ifMon.pck.AR0_effective_addr_layer2[5*4+:4], ifMon.pck.AR0_effective_addr_layer2[6*4+:4], ifMon.pck.AR0_effective_addr_layer2[7*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer2[8*4+:4], ifMon.pck.AR0_effective_addr_layer2[9*4+:4], ifMon.pck.AR0_effective_addr_layer2[10*4+:4], ifMon.pck.AR0_effective_addr_layer2[11*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer2[12*4+:4], ifMon.pck.AR0_effective_addr_layer2[13*4+:4], ifMon.pck.AR0_effective_addr_layer2[14*4+:4], ifMon.pck.AR0_effective_addr_layer2[15*4+:4] ),
                        UVM_LOW)
                    `uvm_info("","Effective_addr_layer3 is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        ifMon.pck.AR0_effective_addr_layer3[0*4+:4], ifMon.pck.AR0_effective_addr_layer3[1*4+:4], ifMon.pck.AR0_effective_addr_layer3[2*4+:4], ifMon.pck.AR0_effective_addr_layer3[3*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer3[4*4+:4], ifMon.pck.AR0_effective_addr_layer3[5*4+:4], ifMon.pck.AR0_effective_addr_layer3[6*4+:4], ifMon.pck.AR0_effective_addr_layer3[7*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer3[8*4+:4], ifMon.pck.AR0_effective_addr_layer3[9*4+:4], ifMon.pck.AR0_effective_addr_layer3[10*4+:4], ifMon.pck.AR0_effective_addr_layer3[11*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer3[12*4+:4], ifMon.pck.AR0_effective_addr_layer3[13*4+:4], ifMon.pck.AR0_effective_addr_layer3[14*4+:4], ifMon.pck.AR0_effective_addr_layer3[15*4+:4] ),
                        UVM_LOW)
                    `uvm_info("","Effective_addr_layer4 is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        ifMon.pck.AR0_effective_addr_layer4[0*4+:4], ifMon.pck.AR0_effective_addr_layer4[1*4+:4], ifMon.pck.AR0_effective_addr_layer4[2*4+:4], ifMon.pck.AR0_effective_addr_layer4[3*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer4[4*4+:4], ifMon.pck.AR0_effective_addr_layer4[5*4+:4], ifMon.pck.AR0_effective_addr_layer4[6*4+:4], ifMon.pck.AR0_effective_addr_layer4[7*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer4[8*4+:4], ifMon.pck.AR0_effective_addr_layer4[9*4+:4], ifMon.pck.AR0_effective_addr_layer4[10*4+:4], ifMon.pck.AR0_effective_addr_layer4[11*4+:4], 
                        ifMon.pck.AR0_effective_addr_layer4[12*4+:4], ifMon.pck.AR0_effective_addr_layer4[13*4+:4], ifMon.pck.AR0_effective_addr_layer4[14*4+:4], ifMon.pck.AR0_effective_addr_layer4[15*4+:4] ),
                        UVM_LOW)

                    for(i=0; i<16; i++) begin
                        Effective_addr[i] = 0;
                    end
                    for(i=0; i<monitored_EDA; i++) begin
                        Effective_addr[i] = ifMon.pck.AR0_effective_addr_layer4[i*4+:4];
                    end

                    `uvm_info("","Effective_addr is",UVM_LOW)
                    `uvm_info("",$sformatf("%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ,%d ", 
                        Effective_addr[0], Effective_addr[1], Effective_addr[2], Effective_addr[3], 
                        Effective_addr[4], Effective_addr[5], Effective_addr[6], Effective_addr[7], 
                        Effective_addr[8], Effective_addr[9], Effective_addr[10], Effective_addr[11], 
                        Effective_addr[12], Effective_addr[13], Effective_addr[14], Effective_addr[15]), 
                        UVM_LOW)
                end
            join
        end
        end
        end

    // if(bDAACheckEnable) begin
        // forever begin
            // @(ifMon.pck);
            

        // end 
    // end
   
    join
endtask

task vip_dut_mon::shutdown_phase (uvm_phase phase);
   super.shutdown_phase(phase);
endtask

function void vip_dut_mon::extract_phase(uvm_phase phase);
   super.extract_phase(phase);
endfunction

function void vip_dut_mon::check_phase  (uvm_phase phase);
   super.check_phase(phase);
endfunction

function void vip_dut_mon::report_phase (uvm_phase phase);
   super.report_phase(phase);
endfunction

function void vip_dut_mon::final_phase  (uvm_phase phase);
   super.final_phase(phase);
endfunction


`endif
