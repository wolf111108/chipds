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


typedef int input_vector_type [768][8] ;
typedef int weight_vector_type [768][256] ;

typedef int input_config_type [48*6*8] ;
typedef int weight_config_type [32*768] ;

import "DPI-C" function void rm_main();
import "DPI-C" function int unsigned rm_get_itsb_exp(int unsigned uiPtr );

function automatic input_vector_type input_vector_from_file ( input string strFileName );

   integer  iVecFile ;
   integer  iCode    ;
   string   strLine  ;

   iVecFile = $fopen( strFileName , "r" );
   if( iVecFile == 0 )
   begin
      `uvm_fatal("", $sformatf("%s does not exist!",strFileName ) )
   end

   //while( ! $feof( iVecFile ) )
   for(int i=0;i<16;i++)
   begin
      
      if( $fgets( strLine , iVecFile ) != 0 )
      begin
         if( strLine.substr(0,5) != "Vector" )
         begin
            //`uvm_info("", $sformatf("\n%s", strLine.substr(0,5) ) , UVM_LOW );
            for(int j=0;j<768;j++)
            begin
               int iIdx = 0;
               string strTmp ;

               while( (strLine.getc( iIdx ) != " ") && ( iIdx < strLine.len() ) )
               begin
                  iIdx++;
               end
            
               strTmp = strLine.substr(0,iIdx-1) ;
               if( strTmp[0] == "-" )
               begin
                  strTmp = strTmp.substr(1,strTmp.len()-1);
                  input_vector_from_file[j][i/2] = -(strTmp.atoi()) ;
               end
               else
               begin
                  input_vector_from_file[j][i/2] = strTmp.atoi() ;
               end
               //`uvm_info("",$sformatf("[%0d][%0d] = %s(%0d) %s", j,i/2,strLine.substr(0,iIdx-1),iIdx,strLine.substr(0,32)),UVM_LOW);

               strLine = strLine.substr(iIdx+1,strLine.len()-1);

            end
         end
      end

   end

   //------------------------------------------------------------------------------
   // Show input vector values
   //------------------------------------------------------------------------------
   begin

   string strTmp = "";

   strTmp = "Input vector value\n" ;

   for(int i=0;i<8;i++)
   begin

      strTmp = {strTmp, $sformatf("input[0~768][%0d] :",i)} ;

      for(int j=0;j<768;j++)
      begin
         if( j < 10 || j > 758 )
         begin
            strTmp = {strTmp, $sformatf("%0d,",input_vector_from_file[j][i])} ;
         end
         else if( j == 10 )
         begin
            strTmp = {strTmp, " ...... " } ;
         end
      end

      strTmp = {strTmp,"\n"};

   end

   `uvm_info("",$sformatf("\n%s",strTmp),UVM_LOW);

   end

   $fclose( iVecFile );

endfunction

function automatic input_config_type convert_input_vector_to_config (input input_vector_type iInputVector );

for(int i=0;i<6;i++)   // 12/d = 12/2 = 6
begin
   for(int j=0;j<48;j++)   // 768/t = 768/16 = 48
   begin
      for(int k=0;k<8;k++) // p = 8
      begin
         for( int m=0;m<16;m++)
         begin
            convert_input_vector_to_config[i * 48 * 8 + j * 8 + k ][m*2+:2] =  iInputVector[j*16+m][k][(5-i)*2+:2] ;
         end
      end
   end
end

endfunction

function automatic weight_vector_type weight_vector_from_file ( input string strFileName );

   integer  iVecFile ;
   integer  iCode    ;
   string   strLine  ;

   iVecFile = $fopen( strFileName , "r" );
   if( iVecFile == 0 )
   begin
      `uvm_fatal("", $sformatf("%s does not exist!",strFileName ) )
   end

   //while( ! $feof( iVecFile ) )
   for(int i=0;i<256*2;i++)
   begin
      
      if( $fgets( strLine , iVecFile ) != 0 )
      begin
         if( strLine.substr(0,5) != "Weight" )
         begin
            //`uvm_info("", $sformatf("\n%s", strLine.substr(0,5) ) , UVM_LOW );
            for(int j=0;j<768;j++)
            begin
               int iIdx = 0;
               string strTmp ;

               while( (strLine.getc( iIdx ) != " ") && ( iIdx < strLine.len() ) )
               begin
                  iIdx++;
               end
            
               strTmp = strLine.substr(0,iIdx-1) ;
               if( strTmp[0] == "-" )
               begin
                  strTmp = strTmp.substr(1,strTmp.len()-1);
                  weight_vector_from_file[j][i/2] = -(strTmp.atoi()) ;
               end
               else
               begin
                  weight_vector_from_file[j][i/2] = strTmp.atoi() ;
               end
               //`uvm_info("",$sformatf("[%0d][%0d] = %s(%0d) %s", j,i/2,strLine.substr(0,iIdx-1),iIdx,strLine.substr(0,32)),UVM_LOW);

               strLine = strLine.substr(iIdx+1,strLine.len()-1);

            end
         end
      end

   end


   //------------------------------------------------------------------------------
   // Show weight vector values
   //------------------------------------------------------------------------------
   begin

   string strTmp = "";

   strTmp = "Weight vector value\n" ;

   for(int i=0;i<256;i++)
   begin

      if( i < 10 || i > 246 )
      begin

         strTmp = {strTmp, $sformatf("weight[%3d][0~255] :",i)} ;

         for(int j=0;j<768;j++)
         begin
            if( j < 10 || j > 758 )
            begin
               strTmp = {strTmp, $sformatf("%0d,",weight_vector_from_file[j][i])} ;
            end
            else if( j == 10 )
            begin
               strTmp = {strTmp, " ...... " } ;
            end
         end

         strTmp = {strTmp,"\n"};

      end

   end
   `uvm_info("",$sformatf("\n%s",strTmp),UVM_LOW);

   end

   $fclose( iVecFile );

endfunction

function automatic weight_config_type convert_weight_vector_to_config (input weight_vector_type iWeightVector );
// changed by Zhyzhao {
for(int k=0;k<768;k++) // 
begin
for(int j=0;j<32;j++)   // 256/(32/4) = 128/8 = 32
begin
    for( int m=0;m<8;m++)
    begin
        convert_weight_vector_to_config[k * 32 + j][m*4+:4] =  iWeightVector[k][j*8+m][0+:4] ;
    end
end
end

//}
 
// changed by gxli
// for(int i=0;i<3;i++)   // 12/d = 12/4 = 3
// begin
   // for(int j=0;j<16;j++)   // 128/(32/4) = 128/8 = 16
   // begin
      // for(int k=0;k<768;k++) // 
      // begin
         // for( int m=0;m<8;m++)
         // begin
            // convert_weight_vector_to_config[(j * 8 + m) * 768 + k ][m*4+:4] =  iWeightVector[j*8+m][k][(2-i)*4+:4] ;
         // end
      // end
   // end
// end
endfunction

