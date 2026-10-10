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

class rst_vip_lib ;

   typedef enum bit {

      RST_VIP_INACTIVE  = 1'H0 ,
      RST_VIP_ACTIVE    = 1'H1

   } eResetType ;

   rst_vip_vif    ifRst ;
   rst_vip_cfg    oCfg  ;

   bit            bReset   ;

   function new (rst_vip_vif ifRst, rst_vip_cfg oCfg);
      this.ifRst  = ifRst  ;
      this.oCfg   = oCfg   ;

      update_reset_if(RST_VIP_INACTIVE) ;

   endfunction

   task update_reset_if (bit bReset);

      ifRst.rst_o    = bReset ;
      ifRst.rst_n_o  = ~bReset ;

   endtask

   task toggle_reset_if ();

      ifRst.rst_o    = ~ifRst.rst_o    ;
      ifRst.rst_n_o  = ~ifRst.rst_n_o  ;

   endtask

   task reset ( );

      update_reset_if(RST_VIP_ACTIVE)  ;

      if(this.oCfg.iLeadingBounceNumber > 0)
      begin
         repeat(this.oCfg.iLeadingBounceNumber)
         begin
            #(this.oCfg.iLeadingBouncePeriod)   ;
            update_reset_if(RST_VIP_INACTIVE)   ;
            #(this.oCfg.iLeadingBouncePeriod)   ;
            update_reset_if(RST_VIP_ACTIVE)     ;
         end
      end
      else if( this.oCfg.iLeadingBounceSeqQue.size > 0 )
      begin
         foreach( this.oCfg.iLeadingBounceSeqQue[i] )
         begin
            #(this.oCfg.iLeadingBounceSeqQue[i]) ;
            toggle_reset_if() ;
         end
         #(this.oCfg.iLeadingBounceSeqQue[$]) ;
         update_reset_if(RST_VIP_ACTIVE)  ;
      end

      #(this.oCfg.iActivePeriod) ;

      update_reset_if(RST_VIP_INACTIVE);

      if(this.oCfg.iTailingBounceNumber > 0)
      begin
         repeat(this.oCfg.iTailingBounceNumber)
         begin
            #(this.oCfg.iTailingBouncePeriod)   ;
            update_reset_if(RST_VIP_ACTIVE)   ;
            #(this.oCfg.iTailingBouncePeriod)   ;
            update_reset_if(RST_VIP_INACTIVE)     ;
         end
      end
      else if( this.oCfg.iTailingBounceSeqQue.size > 0 )
      begin
         foreach( this.oCfg.iTailingBounceSeqQue[i] )
         begin
            #(this.oCfg.iTailingBounceSeqQue[i]) ;
            toggle_reset_if() ;
         end
         #(this.oCfg.iTailingBounceSeqQue[$]) ;
         update_reset_if(RST_VIP_INACTIVE);
      end
   endtask

endclass

