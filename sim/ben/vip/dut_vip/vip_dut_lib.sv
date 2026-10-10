////////////////////////////////////////////////////////////////////////////////
// 
//------------------------------------------------------------------------------
//  This confidential and proprietary software may be used only as authorized
//  by a licensing agreement from eWave Technology Inc.
//  In the event of publication, the following notice is applicable :
//
//  (C) COPYRIGHT ${YEAR} eWave TECHNOLOGY INC.
//  ALL RIGHTS RESERVED
//
//  The entire notice above must be reproduced on all authorized copies.
//------------------------------------------------------------------------------
//
//  Create  : ${TIME}
//  Abstract:
//
////////////////////////////////////////////////////////////////////////////////

`ifndef VIP_DUT_LIB__SV 
`define VIP_DUT_LIB__SV

class vip_dut_lib ;

   string            strObjName ;
   vip_dut_vif ifVIP ;

   function new (string strObjName, vip_dut_vif ifVIP);
      this.strObjName   = strObjName ;
      this.ifVIP        = ifVIP ;
   endfunction

endclass

`endif
