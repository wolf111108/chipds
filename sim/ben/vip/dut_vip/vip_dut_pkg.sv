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

`ifndef VIP_DUT_PKG__SV 
`define VIP_DUT_PKG__SV

package vip_dut_pkg ;

   import uvm_pkg::*;

   typedef virtual vip_dut_if       vip_dut_vif ;
   typedef virtual vip_dut_mon_if   vip_dut_mon_vif ;
   
   typedef class vip_dut_trx ;
   typedef class vip_dut_seq ;
   typedef class vip_dut_sqr ;
   typedef class vip_dut_drv ;
   typedef class vip_dut_mon ;
   typedef class vip_dut_agt ;
   typedef class vip_dut_mdl ;
   typedef class vip_dut_scb ;
   typedef class vip_dut_env ;
   
   `include "vip_dut_typ.sv"
   `include "vip_dut_lib.sv"
   `include "vip_dut_trx.sv"
   `include "vip_dut_seq.sv"
   `include "vip_dut_sqr.sv"
   `include "vip_dut_drv.sv"
   `include "vip_dut_mon.sv"
   `include "vip_dut_agt.sv"
   `include "vip_dut_mdl.sv"
   `include "vip_dut_scb.sv"
   `include "vip_dut_env.sv"

endpackage



`endif
