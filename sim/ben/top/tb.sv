////////////////////////////////////////////////////////////////////////////////
// 
//------------------------------------------------------------------------------
//  This confidential and proprietary software may be used only as authorized
//  by a licensing agreement from Ewave Technology Inc.
//  In the event of publication, the following notice is applicable :
//
//  (C) COPYRIGHT 2017 EWAVE TECHNOLOGY INC.
//  ALL RIGHTS RESERVED
//
//  The entire notice above must be reproduced on all authorized copies.
//------------------------------------------------------------------------------
//
//  Abstract :
//  
//
////////////////////////////////////////////////////////////////////////////////

`timescale 1 ns / 1 ns

module tb ;

//clock & reset

clk_vip_if   sys_clk_1G  () ;
rst_vip_if   sys_rst_1G  () ;
clk_vip_if   sys_clk_200M  () ;
rst_vip_if   sys_rst_200M  () ;

wire     clk_1G ;
wire     rst_n_1G ;
wire     rst_1G ;

wire     clk_200M ;
wire     rst_n_200M ;
wire     rst_200M ;

assign   clk_1G  = sys_clk_1G.clk_o ;
assign   rst_1G   = sys_rst_1G.rst_o ;
assign   rst_n_1G = sys_rst_1G.rst_n_o ;

assign   clk_200M  = sys_clk_200M.clk_o ;
assign   rst_200M   = sys_rst_200M.rst_o ;
assign   rst_n_200M = sys_rst_200M.rst_n_o ;

wire                          ena                  ;
wire                          config_valid         ;
wire                          config_value         ;
wire                          sram_input_en        ;
wire [15:0]                   input_SRAM_init_data ;
wire [15:0]                   weight_SRAM_init_data;
wire config_ack                                    ;
wire quantization_out                              ;
wire [13:0] Q_out                                  ;


vip_dut_if dut_if (
    .clk                      ( clk_200M              )
   ,.ena_o                    ( ena                   )
   ,.config_valid_o           ( config_valid          )
   ,.config_value_o           ( config_value          )
   ,.sram_input_en_o          ( sram_input_en         )
   ,.input_SRAM_init_data_o   ( input_SRAM_init_data  )
   ,.weight_SRAM_init_data_o  ( weight_SRAM_init_data )
   ,.config_ack               ( config_ack            )
   ,.quantization_out_i       ( quantization_out      )
   ,.Q_out_i                  ( Q_out                 )
);

vip_dut_mon_if dut_mon_if (

    .clk                      ( clk_1G                )

   //internal signal
   ,.ITSB0_p0_ITSB_load       ( dut.Digit_Sparsity_Exploiting_Engine0.ITSB0_p0.ITSB_load     )
   ,.ITSB0_p0_ITS_from_SRAM   ( dut.Digit_Sparsity_Exploiting_Engine0.ITSB0_p0.ITS_from_SRAM )
   ,.ITSB1_p0_ITSB_load       ( dut.Digit_Sparsity_Exploiting_Engine0.ITSB1_p0.ITSB_load     )
   ,.ITSB1_p0_ITS_from_SRAM   ( dut.Digit_Sparsity_Exploiting_Engine0.ITSB1_p0.ITS_from_SRAM )

   ,.ITSB0_compute_finish     ( dut.Digit_Sparsity_Exploiting_Engine0.ITSB0_compute_finish )
   ,.ITSB1_compute_finish     ( dut.Digit_Sparsity_Exploiting_Engine0.ITSB1_compute_finish )
   ,.EDA_FIFO_loading0        ( dut.Digit_Sparsity_Exploiting_Engine0.EDA_FIFO_loading0 )
   ,.EDA_FIFO_loading1        ( dut.Digit_Sparsity_Exploiting_Engine0.EDA_FIFO_loading1 )
   ,.D_reg                    ( dut.Digit_Sparsity_Exploiting_Engine0.digit_sparsity_detector0.D_reg )
   ,.Zero_counter_0           ( dut.Digit_Sparsity_Exploiting_Engine0.digit_sparsity_detector0.Zero_counter0 )  
   ,.Zero_counter_1           ( dut.Digit_Sparsity_Exploiting_Engine0.digit_sparsity_detector0.Zero_counter1 )
   ,.EDN0                     ( dut.Digit_Sparsity_Exploiting_Engine0.EDN_generator0.EDN0 )
   ,.EDN1                     ( dut.Digit_Sparsity_Exploiting_Engine0.EDN_generator0.EDN1 )
   ,.AR0_effective_addr_layer1    ( dut.Digit_Sparsity_Exploiting_Engine0.Address_Router0.effective_addr_layer1  )
   ,.AR0_effective_addr_layer2    ( dut.Digit_Sparsity_Exploiting_Engine0.Address_Router0.effective_addr_layer2  )
   ,.AR0_effective_addr_layer3    ( dut.Digit_Sparsity_Exploiting_Engine0.Address_Router0.effective_addr_layer3  )
   ,.AR0_effective_addr_layer4    ( dut.Digit_Sparsity_Exploiting_Engine0.Address_Router0.effective_addr_layer4  )
   ,.AR1_effective_addr_layer1    ( dut.Digit_Sparsity_Exploiting_Engine0.Address_Router1.effective_addr_layer1  )
   ,.AR1_effective_addr_layer2    ( dut.Digit_Sparsity_Exploiting_Engine0.Address_Router1.effective_addr_layer2  )
   ,.AR1_effective_addr_layer3    ( dut.Digit_Sparsity_Exploiting_Engine0.Address_Router1.effective_addr_layer3  )
   ,.AR1_effective_addr_layer4    ( dut.Digit_Sparsity_Exploiting_Engine0.Address_Router1.effective_addr_layer4  )

   ,.Significance_counter     ( dut.Controller0.Significance_counter  )
   ,.Input_seg_counter        ( dut.Controller0.Input_seg_counter )
   ,.input_token_addr         ( dut.Controller0.input_token_addr )
);

//dut instance
Accelerator_top dut (
    .clk_1G                ( clk_1G                )  //i
   ,.rst_n_1G              ( rst_n_1G              )  //i
   ,.clk_200M              ( clk_200M              )  //i
   ,.rst_n_200M            ( rst_n_200M            )  //i
   ,.ena                   ( ena                   )  //i
   ,.sram_input_en         ( sram_input_en         )  //i
   ,.config_valid          ( config_valid          )  //i
   ,.config_value          ( config_value          )  //i
   ,.input_SRAM_init_data  ( input_SRAM_init_data  )  //i [32-1:0]
   ,.weight_SRAM_init_data ( weight_SRAM_init_data )  //i [32-1:0]
   ,.config_ack            ( config_ack            )  //o
   ,.quantization_out      ( quantization_out      )  //o 
   ,.Q_out                 ( Q_out                 )  //o [14-1:0]
);


`ifdef WAVES

   `ifdef VCS
   initial
   begin
	#2696350		//160
      $vcdplusfile("test.vpd");
      $vcdpluson(0);
     #19312
	$finish;
   end
   `endif

   `ifdef IRUN
   initial begin
      $shm_open("./test.shm");
      $shm_probe(tb,"asc");
   end   
   `endif

`endif

endmodule

