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

interface rst_vip_if ;

   logic rst_o ;
   logic rst_n_o ;
   
   initial
   begin
      rst_o = 1'H1 ;
      rst_n_o = 1'H0 ;
   end

endinterface

typedef virtual rst_vip_if rst_vip_vif ;
