////////////////////////////////////////////////////////////////////////////////
// 
//------------------------------------------------------------------------------
//  This confidential and proprietary software may be used only as authorized
//  by a licensing agreement from Ewave Technology Inc.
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

`ifndef VIP_DUT_IF__SV 
`define VIP_DUT_IF__SV

interface vip_dut_if #(

   parameter   PNUM = 8,
   parameter   BNUM = 128 ,
   parameter   OUT_W = 14

) (

    input   wire              clk
   ,output  wire              ena_o
   ,output  wire              config_valid_o
   ,output  wire              config_value_o
   ,output  wire              sram_input_en_o
   ,output  wire  [15:0]      input_SRAM_init_data_o
   ,output  wire  [15:0]      weight_SRAM_init_data_o
   ,input   wire              config_ack
   ,input   wire              quantization_out_i 
   ,input   wire  [OUT_W-1:0] Q_out_i

);

bit            bEnable              ;
bit            bConfigValid         ;
bit            bConfigValue         ;
bit            bSramInputEn         ;
bit   [15:0]   bInputSramInitData   ;
bit   [15:0]   bWeightSramInitData  ;

assign ena_o                   = bEnable              ;
assign config_valid_o          = bConfigValid         ;
assign config_value_o          = bConfigValue         ;
assign sram_input_en_o         = bSramInputEn         ;
assign input_SRAM_init_data_o  = bInputSramInitData   ;
assign weight_SRAM_init_data_o = bWeightSramInitData  ;

   initial
   begin
      bEnable             = '0 ;
      bConfigValid        = '0 ;
      bConfigValue        = '0 ;
      bSramInputEn        = '0 ;
      bInputSramInitData  = '0 ;
      bWeightSramInitData = '0 ;
   end

   clocking mck @(posedge clk);
      default input #1step output #0 ;
      output   bEnable              ;
      output   bConfigValid         ;
      output   bConfigValue         ;
      output   bSramInputEn         ;
      output   bInputSramInitData   ;
      output   bWeightSramInitData  ;
      input    config_ack           ;
      input    quantization_out_i        ;
      input    Q_out_i                   ;
   endclocking
//
//   clocking sck @(posedge clk);
//
//   endclocking
//
//   clocking pck @(posedge clk);
//
//   endclocking
//
//   modport mst ( ) ;
//   modport slv ( ) ;
//   modport mon ( ) ;

endinterface

interface vip_dut_mon_if #(

   parameter   PNUM = 8,
   parameter   BNUM = 128 ,
   parameter   OUT_W = 14

) (

    input   wire              clk
   ,input   wire              ITSB0_p0_ITSB_load
   ,input   wire  [31:0]      ITSB0_p0_ITS_from_SRAM
   ,input   wire              ITSB1_p0_ITSB_load
   ,input   wire  [31:0]      ITSB1_p0_ITS_from_SRAM

   ,input   wire              ITSB0_compute_finish
   ,input   wire              ITSB1_compute_finish
   ,input   wire              EDA_FIFO_loading0
   ,input   wire              EDA_FIFO_loading1
   ,input   wire  [15:0]      D_reg
   ,input   wire  [4*15-1:0]  Zero_counter_0
   ,input   wire  [4*15-1:0]  Zero_counter_1
   ,input   wire  [4:0]       EDN0
   ,input   wire  [4:0]       EDN1
   ,input   wire  [4*16-1:0]  AR0_effective_addr_layer1
   ,input   wire  [4*16-1:0]  AR0_effective_addr_layer2
   ,input   wire  [4*16-1:0]  AR0_effective_addr_layer3
   ,input   wire  [4*16-1:0]  AR0_effective_addr_layer4
   ,input   wire  [4*16-1:0]  AR1_effective_addr_layer1
   ,input   wire  [4*16-1:0]  AR1_effective_addr_layer2
   ,input   wire  [4*16-1:0]  AR1_effective_addr_layer3
   ,input   wire  [4*16-1:0]  AR1_effective_addr_layer4

   ,input   wire  [2:0]       Significance_counter
   ,input   wire  [5:0]       Input_seg_counter
   ,input   wire  [8:0]       input_token_addr
);

   clocking pck @(posedge clk);
      default input #1step output #0 ;
      input ITSB0_p0_ITSB_load      ;
      input ITSB0_p0_ITS_from_SRAM  ;
      input ITSB1_p0_ITSB_load      ;
      input ITSB1_p0_ITS_from_SRAM  ;
      
      input ITSB0_compute_finish     ;
      input ITSB1_compute_finish     ;
      input EDA_FIFO_loading0        ;
      input EDA_FIFO_loading1        ;
      input D_reg                    ;
      input Zero_counter_0           ;
      input Zero_counter_1           ;
      input EDN0                     ;
      input EDN1                     ;
      input AR0_effective_addr_layer1;
      input AR0_effective_addr_layer2;
      input AR0_effective_addr_layer3;
      input AR0_effective_addr_layer4;

      input AR1_effective_addr_layer1;
      input AR1_effective_addr_layer2;
      input AR1_effective_addr_layer3;
      input AR1_effective_addr_layer4;
      input Significance_counter ;
      input Input_seg_counter    ;
      input input_token_addr     ;
   endclocking
//
//   clocking sck @(posedge clk);
//
//   endclocking
//
//   clocking pck @(posedge clk);
//
//   endclocking
//
//   modport mst ( ) ;
//   modport slv ( ) ;
//   modport mon ( ) ;

endinterface


//typedef virtual vip_dut_if vip_dut_vif ;

`endif

