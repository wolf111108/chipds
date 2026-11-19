# rtl_v2 production sources; paths are relative to the repository root.
# Example: iverilog -g2012 -c rtl_v2/filelist_v2.f -s bsc_accel_v2
# 注意: 显式列出复用 DSP 源文件, 防止与旧 rtl/filelist.f 重复定义。

# ---- v2 参数 ------------------------------------------------------
+incdir+rtl_v2

# ---- 顶层 ----------------------------------------------------------
rtl_v2/bsc_accel_v2.v

# ---- control -------------------------------------------------------
rtl_v2/control/job_controller.v

# ---- memory ---------------------------------------------------------
rtl_v2/memory/bram_sdp_128_model.v
rtl_v2/memory/bram_sdp_128_ip.v
rtl_v2/memory/bram_sdp_128.v
rtl_v2/memory/operand_store.v

# ---- bsc 前端 -------------------------------------------------------
rtl_v2/bsc/bsc_frontend.v
rtl_v2/bsc/bsc_prepare_bank.v
rtl_v2/bsc/bsc_zero_mask.v
rtl_v2/bsc/bsc_addr_compact.v
rtl_v2/bsc/sparse_issue.v

# ---- compute ---------------------------------------------------------
rtl_v2/compute/operand_join.v
rtl_v2/compute/dsp_mac_array.v
rtl/bg_pe/bg_pe_dsp.sv
rtl/bg_pe/bg_pe_tile.sv
rtl/bg_pe/bg_pe_accumulate.sv
rtl_v2/compute/dsp_mac_array_w4.sv

# ---- output ----------------------------------------------------------
rtl_v2/output/result_reader.v
rtl_v2/output/pot_quantizer.v

# ---- 复用 DSP 模块（保留算术/周期，纳入当前类型和风格审查） -------------------------
rtl/dsp/dsp48e1_mul_model.sv
rtl/dsp/dsp48e1_mul.sv
rtl/dsp/bg_dsp_pack_2x2.sv
rtl/dsp/bg_dsp_mac_2x2.sv

rtl_board/board_byte_top.v
rtl_board/board_platform.v
rtl_board/board_uart_top.v
rtl_board/instruction_bram.v
rtl_board/mem128_axi512.v
rtl_board/uart_packet.v
rtl_board/uart_rx.v
rtl_board/uart_tx.v
rtl_board/vc709_top.v
rtl_npu/npu_core.v
rtl_npu/npu_divider.v
rtl_npu/npu_divider_ip.v
rtl_npu/softmax_row.v
rtl_npu/udiv_iter.v
