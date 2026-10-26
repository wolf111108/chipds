# rtl_v2 — BSC + DSP packing + PoT

按 [spec v1.0](../docs/spec_v2/README.md) 实现的单时钟核心。**M00–M11 已全部实现并互连；本轮完成源代码审阅、语法、展开与静态检查，功能验收由本地验证完成。**

本轮实现基线为 `1b33c01c0dc523f7b3e5db202db936485a2df53e`。完整修改理由、优化取舍、端口迁移和检查结果见 [IMPLEMENTATION_NOTES.md](IMPLEMENTATION_NOTES.md)。

## 模块

| 模块 | 实现职责 |
| --- | --- |
| `bsc_accel_v2` | 外部 load/cmd/out/status 与全部内部通道连接 |
| `job_controller` | 配置检查、任务状态机、退休闭合、结果与状态计数 |
| `operand_store` | 四区图像装载、独立 ACT2/WEIGHT4 返回信用、参数表 |
| `bsc_frontend` | 高 BG 到低 BG 的双 bank 请求计划与有序描述符 |
| `bsc_prepare_bank` | C1/C2/C3 准备、ACTIVE 数据保管、明确释放 |
| `bsc_zero_mask` / `bsc_addr_compact` | 补偿感知共享 K 判定、前缀计数、有序地址压缩 |
| `sparse_issue` | 按真实有效 K 发射，空/非空 tile 统一关闭 |
| `operand_join` | 四槽预留、完整 tag 核对、乱序返回与顺序 MAC |
| `dsp_mac_array` | 2×2 核心阵列、输入 padding、三段影子退休 |
| `result_reader` | 单槽结果读出，token 外循环、channel 内循环 |
| `pot_quantizer` | bias33 → PoT/RNE64 → Q4/Q8 饱和，三槽弹性流水 |

`rtl/dsp/` 四个生产源原样复用。名称中的 `dsp48e1_mul_model.sv` 是 spec 明确指定的可移植 DSP 运算后端，并非本轮读取的验证参考模型。

## 编译入口

从仓库根目录使用 `rtl_v2/filelist_v2.f`。每个依赖宏的 RTL 文件显式包含 `config_v2.vh`，filelist 提供 `+incdir+rtl_v2`。混合源含 SystemVerilog DSP 模块，应使用支持 SystemVerilog 的编译模式。

默认 `P=8, C=256, USE_DSP48E1=0`；可在命令行设置 `V2_P`、`V2_C`、`V2_USE_DSP48E1`。其他协议常量保持 spec v1.0 定义。基础检查覆盖 P2/C16、P4/C32、P8/C256：

```sh
python -m pip install pyslang==12.1.0
python scripts/check_rtl_v2.py
python scripts/check_rtl_v2.py --profile 2x16 --show-diagnostics
```

该入口只解析生产源码、展开顶层并运行静态分析，不执行时钟激励、不加载参考模型。输出分别报告错误、新增告警和原样复用 DSP 的既有类型告警。

`USE_DSP48E1=1` 需要真实的 Xilinx UNISIM/DSP48E1 库。本轮检查使用可移植后端，没有用空原语替身代替该库；Vivado 综合、布局布线和时序仍需板级流程确认。

## 本地验证接入

外部五个 ready/valid 通道的字段、位宽和位序保持不变。内部命名统一为：

- 接收上下文的模块使用 `context_i`；controller 输出使用 `context_o`，避开 SystemVerilog 关键字 `context`。
- controller 的 tile 关闭事件使用 `tile_issued_valid/tile_issued_payload`。
- 寄存器 `*_q`、下一状态 `*_d`、接受事件 `*_fire`；有效 mask 为 1。
- 验证 adapter 的 named-port 连接需同步上述名称；依赖旧内部层级名称的监视器也需调整。本轮未修改 `sim_v2` 或参考模型。

成功结束仍要求最后 `out_valid && out_ready && out_payload[81]`，随后接收 status。读出器空、最后 tile 发完和最后 MAC 退休都只是各自阶段的完成条件。

## 系统外壳

核心范围为 M00–M11。旧串行接口、CDC、DDR/PCIe 和板级适配按 spec §01.7 单列；参见 [wrappers/README.md](wrappers/README.md)。已删除只有 clk/rst 的空兼容模块，避免把接口占位文件当作实现。
