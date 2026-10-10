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

class rst_vip_cfg ;

   typedef enum bit {
      RST_VIP_LEADING   ,
      RST_VIP_TAILING
   } ePositionType ;

   bit   iLeadingBounceWithX  ;
   bit   iTailingBounceWithX  ;

   int   iLeadingBouncePeriod ;
   int   iLeadingBounceNumber ;

   int   iTailingBouncePeriod ;
   int   iTailingBounceNumber ;

   int   iLeadingBounceSeqQue [$] ;
   int   iTailingBounceSeqQue [$] ;

   int   iActivePeriod     ;

   rand  int   iRndPeriod  ;

   function new ( int iActivePeriod = 1000 );
   
      this.iLeadingBounceNumber  = 0;
      this.iLeadingBouncePeriod  = 0 ;
      
      this.iTailingBouncePeriod  = 0 ;
      this.iTailingBounceNumber  = 0 ;

      this.iLeadingBounceSeqQue  = {} ;
      this.iTailingBounceSeqQue  = {} ;
      
      this.iActivePeriod = iActivePeriod ;


   endfunction

   function bit add_rand_seq (ePositionType eBounceType = RST_VIP_LEADING ,int iNumber = 10 , int iRndMax = 10 , int iRndMin = 5);

      if(   iNumber <= 0   ||
            iRndMax  <= 0  ||
            iRndMin  <= 0  ||
            iRndMin  >= iRndMax )
      begin

         return 0 ;

      end

      for(int i=0;i<iNumber;i++)
      begin
         this.randomize() with {iRndPeriod <= iRndMax ; iRndPeriod >= iRndMin ;} ;
         case(eBounceType)
         RST_VIP_LEADING   : iLeadingBounceSeqQue.push_back(iRndPeriod) ;
         RST_VIP_TAILING   : iTailingBounceSeqQue.push_back(iRndPeriod) ;
         endcase
      end

      return 1 ;

   endfunction

endclass

