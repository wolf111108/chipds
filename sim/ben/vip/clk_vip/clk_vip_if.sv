
////////////////////////////////////////////////////////////////////////////////
// 
//------------------------------------------------------------------------------
//  This confidential and proprietary software may be used only as authorized
//  by a licensing agreement from Ewave Technology Inc.
//  In the event of publication, the following notice is applicable :
//
//  (C) COPYRIGHT 2018 eWave TECHNOLOGY INC.
//  ALL RIGHTS RESERVED
//
//  The entire notice above must be reproduced on all authorized copies.
//------------------------------------------------------------------------------
//
//  Abstract :
//  
//
////////////////////////////////////////////////////////////////////////////////

interface clk_vip_if ;

   logic clk_o ;
   logic ref_o ;

   //Configure the initial value here
   initial
   begin
      clk_o = 1'H1 ;
   end

endinterface

typedef virtual clk_vip_if clk_vip_vif ;
