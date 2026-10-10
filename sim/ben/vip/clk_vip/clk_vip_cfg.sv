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

class clk_vip_cfg ;

   real  rPeriodHigh    ;
   real  rPeriodLow     ;
   real  rPeriod        ;
   // added by Zhyzhao {
   real  InputDelay     ;
   // }

   real  rFrequency     ;

   real  rJitterRising  ;  //not supported yet
   real  rJitterFalling ;  //not supported yet

   real  rJitterRisingMin  ;
   real  rJitterRisingMax  ;
   real  rJitterFallingMin ;
   real  rJitterFallingMax ;

   real  rDutyCycle     ;

   function new ( real rPeriod = 20.0 , real rFrequency = 50000000.0, real InputDelay = 0.0);

      this.rPeriod      = rPeriod      ;
      this.rFrequency   = rFrequency   ;
      this.InputDelay   = InputDelay   ;

   endfunction

   // added by zhyzhao {
   function bit set_inputdelay ( real InputDelay = 0.0 );
      this.InputDelay   = InputDelay   ;
      return 1 ;
   endfunction
   
   // }
   function bit set_period ( real rPeriod = 20.0 );
      
      if( rPeriod > 0 )
      begin

         this.rPeriod= rPeriod ;
         rPeriodHigh = rPeriod/2 ;
         rPeriodLow  = rPeriod - rPeriodHigh ;
         rFrequency  = 1000000000.0 / rPeriod ;
   
         return 1 ;

      end
      else
      begin

         $display("@%t : [ERR] Period(%0f) is less than 0 !!!",$time, rPeriod );

         return 0 ;

      end

   endfunction

   function bit set_frequency ( real rFrequency = 50000000.0 );

      return set_period( 1000000000.0 / rFrequency ) ;

   endfunction

   function bit set_high_low ( real rPeriodHigh = 10.0 , real rPeriodLow = 10.0);

      if( rPeriodHigh > 0 && rPeriodLow > 0 )
      begin

         this.rPeriodHigh  = rPeriodHigh  ;
         this.rPeriodLow   = rPeriodLow   ;
         this.rPeriod      = rPeriodHigh + rPeriodLow ;
         this.rFrequency   = 1000000000.0 / this.rPeriod ;

         return 1 ;
      end
      else
      begin
         return 0 ;
      end

   endfunction

endclass

