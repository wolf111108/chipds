# rtl_v2 filelist (v2.0)
# 使用: iverilog -g2005-sv -c rtl_v2/filelist_v2.f -s tb_xxx
# 注意: 显式列出复用 DSP 源文件, 防止与旧 rtl/filelist.f 重复定义。

# ---- v2 参数 ------------------------------------------------------
rtl_v2/config_v2.vh

# ---- 顶层 ----------------------------------------------------------
rtl_v2/bsc_accel_v2.v

# ---- control -------------------------------------------------------
rtl_v2/control/job_controller.v

# ---- memory ---------------------------------------------------------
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

# ---- output ----------------------------------------------------------
rtl_v2/output/result_reader.v
rtl_v2/output/pot_quantizer.v

# ---- 复用的已验证 DSP 模块（原样引用, 不修改） -------------------------
rtl/dsp/dsp48e1_mul_model.sv
rtl/dsp/dsp48e1_mul.sv
rtl/dsp/bg_dsp_pack_2x2.sv
rtl/dsp/bg_dsp_mac_2x2.sv
