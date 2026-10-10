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

`ifndef VIP_DUT_TR__SV 
`define VIP_DUT_TR__SV

class vip_dut_trx extends uvm_sequence_item ;

   typedef enum bit {
      OP_WRITE ,
      OP_READ
   } eOpType ;

   rand int       iAddr ;
   rand int       iData ;

   rand bit [2:0] bRndSignificance ;
   rand bit [1:0] bRndWeightSignificance ;
   rand bit [7:0] bRndNumofTokens ;
   rand bit [5:0] bRndInputSeg ;
   rand bit [3:0] bRndOutputSeg ;
   rand bit [3:0] bRndM0LS1ShiftNum ;
   rand bit [3:0] bRndM0LS2ShiftNum ;
   rand bit [1:0] bRndM0LS3ShiftNum ;
   rand bit [1:0] bRndMode  ;
   rand bit bRndFIRSTWEIGHTCOLUMN;

   rand int       iRndInputMem   [];
   rand int       iRndWeightMem  [];

   rand eOpType   eRndOp;

   constraint cstValid {
      solve bRndNumofTokens   before iRndInputMem ;
      solve bRndInputSeg      before iRndWeightMem ;
	//change by Zhyzhao {
      //iRndInputMem.size    == 144 * 8 ;   // 8 bytes
	//}
	//change by gxli {
      soft iRndInputMem.size    == bRndInputSeg * 8 * 6;   // 8 bytes
	//}
      soft iRndWeightMem.size   == bRndInputSeg * 16 * 16 ;// (input_seg << 4) * 8 bytes
   }

   `uvm_object_utils_begin(vip_dut_trx)

      `uvm_field_int (iAddr , UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (iData , UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (bRndSignificance , UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (bRndWeightSignificance, UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (bRndNumofTokens, UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (bRndInputSeg   , UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (bRndOutputSeg   , UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (bRndM0LS1ShiftNum, UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (bRndM0LS2ShiftNum, UVM_ALL_ON | UVM_NOPACK);
	  `uvm_field_int (bRndMode, UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (bRndFIRSTWEIGHTCOLUMN, UVM_ALL_ON | UVM_NOPACK);
      `uvm_field_int (bRndM0LS3ShiftNum, UVM_ALL_ON | UVM_NOPACK);	
      `uvm_field_enum(eOpType ,eRndOp, UVM_ALL_ON | UVM_NOPACK);
   
   `uvm_object_utils_end

   function new (string name = "vip_dut_trx");
      super.new(name);
   endfunction

   function bit [35:0] cfg_reg () ;
      return {
      bRndFIRSTWEIGHTCOLUMN,
      bRndMode,
      bRndM0LS3ShiftNum,bRndM0LS2ShiftNum,bRndM0LS1ShiftNum,
      bRndOutputSeg,bRndInputSeg,
      bRndNumofTokens,
      bRndWeightSignificance,bRndSignificance
      };
   endfunction

endclass

`endif
