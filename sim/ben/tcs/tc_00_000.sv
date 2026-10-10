class seq_00_000 extends tc_vsequence ;

   `uvm_object_utils(seq_00_000)

   input_vector_type iInputVecMem ;
   input_config_type iInputCfgMem ;

   weight_vector_type iWeightVecMem ;
   weight_config_type iWeightCfgMem ;

   task body();
      `uvm_info("","tc_00_000", UVM_LOW);

      //rm_main();
      //for(int i=0;i<256;i++)
      //begin
      //   `uvm_info("",$sformatf("ITSB[%0d] = %x", i, rm_get_itsb_exp(i)),UVM_LOW)
      //end

      iInputVecMem = input_vector_from_file("../../alg/src/8_input_tokens.txt");
      //iInputVecMem = input_vector_from_file("../../alg/src/QKPV_test/P.txt");
      iInputCfgMem = convert_input_vector_to_config( iInputVecMem ) ;

      iWeightVecMem = weight_vector_from_file("../../alg/src/256_weight_columns.txt");
      //iWeightVecMem = weight_vector_from_file("../../alg/src/QKPV_test/V.txt");
      iWeightCfgMem = convert_weight_vector_to_config( iWeightVecMem ) ;

      `uvm_do_on_with( oDutTx, oEnv.oDutEnv.oAgt.oSqr , {
      eRndOp                  == vip_dut_trx::OP_WRITE ;
      bRndSignificance        == 3'D4  ;
      bRndWeightSignificance  == 2'D0  ;
      bRndNumofTokens         == 8'D96 ;
      bRndInputSeg            == 6'D48 ;
      bRndOutputSeg           == 4'D2  ;
      bRndM0LS1ShiftNum       == 4'D2  ;
      bRndM0LS2ShiftNum       == 4'D3  ;
      bRndM0LS3ShiftNum       == 2'D0  ;
      bRndMode                == 2'D2  ;
      bRndFIRSTWEIGHTCOLUMN  == 1'D1;

      iRndInputMem.size       == 48*8*6 ;
      foreach( iRndInputMem[i] ){
         iRndInputMem[i] == iInputCfgMem[i] ;
      }

      iRndWeightMem.size       == 768*32 ;
      foreach( iRndWeightMem[i] ){
         iRndWeightMem[i] == iWeightCfgMem[i] ;
      }

      })

      #0.5ms;
//      #2.1ms ;
   endtask

endclass 


class tc_00_000 extends tc_base;
   `uvm_component_utils(tc_00_000)

   function new(string name="tc_00_000",uvm_component parent=null);
      super.new(name,parent);
   endfunction

   virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      uvm_config_db#(uvm_object_wrapper)::set(this,"oVSqr.main_phase","default_sequence",seq_00_000::type_id::get());
      //Update clock here
      //oClkCfg.set_period(20.0);
      //oClkCfg.set_frequency(48000000);

      //Update reset here
      //oRstCfg.iActivePeriod = 2000 ;
      //oRstCfg.add_rand_seq(rst_vip_cfg::RST_VIP_LEADING,20);
      //oRstCfg.add_rand_seq(rst_vip_cfg::RST_VIP_TAILING,20);

   endfunction

   virtual function void connect_phase(uvm_phase phase);

      super.connect_phase(phase);

   endfunction : connect_phase

   task run_phase(uvm_phase phase);

      super.run_phase(phase);

   endtask: run_phase
   
   task main_phase(uvm_phase phase);

      super.main_phase(phase);

   endtask : main_phase

endclass
