// The production v2 .v files use Verilog identifiers such as context/release.
// Keep their original language keyword set; testbenches remain SystemVerilog.
`include "rtl_v2/config_v2.vh"
`ifdef SIM_V2_P
  `undef V2_P
  `define V2_P `SIM_V2_P
`endif
`ifdef SIM_V2_C
  `undef V2_C
  `define V2_C `SIM_V2_C
`endif
`begin_keywords "1364-2005"
`include "rtl_v2/control/job_controller.v"
`include "rtl_v2/memory/operand_store.v"
`include "rtl_v2/bsc/bsc_zero_mask.v"
`include "rtl_v2/bsc/bsc_addr_compact.v"
`include "rtl_v2/bsc/bsc_prepare_bank.v"
`include "rtl_v2/bsc/bsc_frontend.v"
`include "rtl_v2/bsc/sparse_issue.v"
`include "rtl_v2/compute/operand_join.v"
`include "rtl_v2/compute/dsp_mac_array.v"
`include "rtl_v2/output/result_reader.v"
`include "rtl_v2/output/pot_quantizer.v"
`include "rtl_v2/bsc_accel_v2.v"
`end_keywords

