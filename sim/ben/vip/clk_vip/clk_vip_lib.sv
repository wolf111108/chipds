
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
`timescale 1ns / 10ps
class clk_vip_lib ;

   clk_vip_vif ifClk ;
   clk_vip_cfg oCfg  ;


   //Period and frequency of Clock
   real        rPeriod ;   //ns
   real        rFrequency ;//Mhz

   //Clock enable signale
   bit         bEnable ;

   //Set 1 to enable printing message
   bit         bPrintMsg ;
   string      strMsg   ;

   function new ( clk_vip_vif ifClk , clk_vip_cfg oCfg );
      this.ifClk = ifClk ;
      this.oCfg  = new() ;

      if( oCfg.rPeriod <= 0 )
      begin
         if( oCfg.rFrequency > 0 )
         begin
            oCfg.rPeriod   = 1000000000.0/oCfg.rFrequency ;
         end
      end
      else 
      begin
         oCfg.rFrequency= 1000000000.0/oCfg.rPeriod ;
      end

      this.oCfg.rPeriod      = oCfg.rPeriod ;
      this.oCfg.rFrequency   = oCfg.rFrequency ;
      this.oCfg.rPeriodHigh  = oCfg.rPeriod/2 ;
      this.oCfg.rPeriodLow   = oCfg.rPeriod - this.oCfg.rPeriodHigh ;
      this.oCfg.InputDelay   = oCfg.InputDelay ;

      this.bEnable = 0 ;
      this.ifClk.clk_o = 0 ;
      this.bPrintMsg = 0 ;

      strMsg = $sformatf("Config clk_vip_lib with Period = %0fns / Freq = %0fHz",
      this.oCfg.rPeriod,this.oCfg.rFrequency) ;
      if( bPrintMsg )
         $display("@%t : %m [INF] %s",$time,strMsg);

   endfunction

   task update_period ( real rPeriod = 20.0 );
      
      //Always update clock when it's low
      @(negedge ifClk.clk_o);
      
      oCfg.rPeriod      = rPeriod ;
      oCfg.rFrequency   = 1000000000.0/rPeriod ;
      oCfg.rPeriodHigh  = oCfg.rPeriod/2 ;
      oCfg.rPeriodLow   = rPeriod - oCfg.rPeriodHigh ;

      //run();
   endtask

   task update_frequency ( real rFrequency = 50000000 );

      update_period(1000000000/rFrequency);

   endtask

   task stop (bit bEdge = 0 );
      if(bEdge)
         @(posedge ifClk.clk_o);
      else
         @(negedge ifClk.clk_o);

      bEnable = 0 ;
   endtask

   task run ;
      bEnable = 1 ;
      #(oCfg.InputDelay)
      fork
         forever
         begin
            ifClk.clk_o = 1'H1 ;
            #(oCfg.rPeriodHigh) ;
            #0 ;
            if(!bEnable) break ;

            ifClk.clk_o = 1'H0 ;
            #(oCfg.rPeriodLow) ;
            #0 ;
            if(!bEnable) break ;
         end
      join_none

   endtask

endclass

