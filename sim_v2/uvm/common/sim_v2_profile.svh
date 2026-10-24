`ifndef SIM_V2_TEST_PROFILE_SVH
`define SIM_V2_TEST_PROFILE_SVH
`include "rtl_v2/config_v2.vh"
`ifdef SIM_V2_P
  `undef V2_P
  `define V2_P `SIM_V2_P
`endif
`ifdef SIM_V2_C
  `undef V2_C
  `define V2_C `SIM_V2_C
`endif
`endif
