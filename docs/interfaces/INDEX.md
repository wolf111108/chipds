# 模块端口定义与时序图

本目录覆盖原ASIC设计；独立新增的 `rtl/dsp/` 核心与 `tests/dsp/` 测试平台见 [DSP packing接口、周期表与验证记录](../DSP_PACKING_CN.md)。生成器与校验器按此边界检查。

分析基线：[`eff876e`](https://github.com/wolf111108/chipds/tree/eff876e024cc9f187e6940b9a050b7b61fa82645)；参考论文：Zhao 等，IEEE TCSI 2025，[DOI 10.1109/TCSI.2025.3601717](https://doi.org/10.1109/TCSI.2025.3601717)。

覆盖 **33 个 Verilog module、4 个 SystemVerilog interface、1 个 program**，共 **391 个外部端口定义、43 张时序图**。RTL 版本、映射网表和形式分析包装模块分别列出。每个条目都有完整端口表、采样条件、时序图、逐拍说明和边界行为。

## 阅读入口

- [论文与 RTL 对应及已确认差异](PAPER_RTL_MAPPING.md)
- [顶层接口](modules/Accelerator_top.md) → [Controller](modules/Controller.md)
- [BSC 输出与时序](modules/Digit_Sparsity_Exploiting_Engine.md) → [DAA](modules/DAA.md) → [Digit_ACC](modules/Digit_ACC.md)
- [初始化写入](modules/Input_SRAM_wr_controller.md)、[权重寻址](modules/Weight_SRAM_controller.md)、[结果串行读出](modules/quantizer.md)
- [覆盖与验证记录](../verification/VALIDATION.md)

## 时序图约定

图由当前 RTL 静态推导，属于指定前提下的接口采样示意；没有标作仿真导出或物理时序签核。`I` 表示上升沿前输入，`O` 表示沿后输出，`pre/post` 表示内部状态的采样侧。SRAM Q 还需等待宏 CLK→Q 延迟。组合模块横轴为测试向量序号。

端口表保留原始宏/参数范围，并按当前 `config1.v` 或模块默认参数展开。`reg` 并不自动表示触发器，例如 Controller 的多项 output reg 与 Weight_addr 为组合逻辑。时钟域、复位值例外和真正的寄存边界写在各模块说明中。

SVG 可在 GitHub 文档中直接显示；对应 `waves/*.json` 是可编辑 WaveDrom 源文件。

## RTL 主通路与控制

| 模块 / 声明 | 端口数 | 源码 |
| --- | ---: | --- |
| [Accelerator_top](modules/Accelerator_top.md) | 13 | [rtl/Accelerator_top.v](../../rtl/Accelerator_top.v#L22) |
| [Address_Router](modules/Address_Router.md) | 9 | [rtl/Address_Router.v](../../rtl/Address_Router.v#L1) |
| [Controller](modules/Controller.md) | 58 | [rtl/Controller.v](../../rtl/Controller.v#L22) |
| [DAA](modules/DAA.md) | 17 | [rtl/DAA.v](../../rtl/DAA.v#L22) |
| [DAA_ha](modules/DAA_ha.md) | 4 | [rtl/DAA_ha.v](../../rtl/DAA_ha.v#L22) |
| [Digit_ACC](modules/Digit_ACC.md) | 10 | [rtl/Digit_ACC.v](../../rtl/Digit_ACC.v#L1) |
| [Digit_Sparsity_Exploiting_Engine](modules/Digit_Sparsity_Exploiting_Engine.md) | 29 | [rtl/Digit_Sparsity_Exploiting_Engine.v](../../rtl/Digit_Sparsity_Exploiting_Engine.v#L24) |
| [ED_mux](modules/ED_mux.md) | 14 | [rtl/EAD_mux.v](../../rtl/EAD_mux.v#L22) |
| [EDN_generator](modules/EDN_generator.md) | 8 | [rtl/EDA_generator.v](../../rtl/EDA_generator.v#L23) |
| [ITSB](modules/ITSB.md) | 11 | [rtl/ITSB.v](../../rtl/ITSB.v#L23) |
| [Input_SRAM_wr_controller](modules/Input_SRAM_wr_controller.md) | 9 | [rtl/Input_SRAM_wr_controller.v](../../rtl/Input_SRAM_wr_controller.v#L23) |
| [Weight_SRAM_controller](modules/Weight_SRAM_controller.md) | 32 | [rtl/Weight_SRAM_controller.v](../../rtl/Weight_SRAM_controller.v#L23) |
| [digit_sparsity_detector](modules/digit_sparsity_detector.md) | 17 | [rtl/digit_sparsity_detector.v](../../rtl/digit_sparsity_detector.v#L22) |
| [input_init_buffer](modules/input_init_buffer.md) | 8 | [rtl/input_init_buffer.v](../../rtl/input_init_buffer.v#L22) |
| [quantizer](modules/quantizer.md) | 7 | [rtl/quantizer.v](../../rtl/quantizer.v#L23) |
| [rst_sync](modules/rst_sync.md) | 3 | [rtl/rst_sync.v](../../rtl/rst_sync.v#L1) |
| [weight_init_buffer](modules/weight_init_buffer.md) | 11 | [rtl/weight_init_buffer.v](../../rtl/weight_init_buffer.v#L22) |

## SRAM 封装与工艺宏

| 模块 / 声明 | 端口数 | 源码 |
| --- | ---: | --- |
| [sram_combo_1024x128](modules/sram_combo_1024x128.md) | 8 | [rtl/sram_combo_1024x128.v](../../rtl/sram_combo_1024x128.v#L1) |
| [sram_combo_512x128](modules/sram_combo_512x128.md) | 8 | [rtl/sram_combo_512x128.v](../../rtl/sram_combo_512x128.v#L1) |
| [sram_combo_512x64](modules/sram_combo_512x64.md) | 8 | [rtl/sram_combo_512x64.v](../../rtl/sram_combo_512x64.v#L1) |
| [TS1N28HPCUHDHVTB1024X128M4SB](modules/TS1N28HPCUHDHVTB1024X128M4SB.md) | 13 | [rtl/ts1n28hpcuhdhvtb1024x128m4sb_170b_ff0p99v0c.v](../../rtl/ts1n28hpcuhdhvtb1024x128m4sb_170b_ff0p99v0c.v#L72) |
| [TS1N28HPCUHDHVTB512X128M4SB](modules/TS1N28HPCUHDHVTB512X128M4SB.md) | 13 | [rtl/ts1n28hpcuhdhvtb512x128m4sb_170b_ff0p99v0c.v](../../rtl/ts1n28hpcuhdhvtb512x128m4sb_170b_ff0p99v0c.v#L72) |
| [TS1N28HPCUHDHVTB512X64M4SB](modules/TS1N28HPCUHDHVTB512X64M4SB.md) | 13 | [rtl/ts1n28hpcuhdhvtb512x64m4sb_170b_ff0p99v0c.v](../../rtl/ts1n28hpcuhdhvtb512x64m4sb_170b_ff0p99v0c.v#L72) |

## 独立乘法器与生成网表

| 模块 / 声明 | 端口数 | 源码 |
| --- | ---: | --- |
| [mult_unsigned_mapped](modules/mult_unsigned_mapped.md) | 3 | [Multiplier_area_analysis/12b_multiplier/RC/MUL_12b_BIT12MUL.v](../../Multiplier_area_analysis/12b_multiplier/RC/MUL_12b_BIT12MUL.v#L6) |
| [MUL_12b_mapped](modules/MUL_12b_mapped.md) | 4 | [Multiplier_area_analysis/12b_multiplier/RC/MUL_12b_BIT12MUL.v](../../Multiplier_area_analysis/12b_multiplier/RC/MUL_12b_BIT12MUL.v#L664) |
| [MUL_12b_RTL](modules/MUL_12b_RTL.md) | 4 | [Multiplier_area_analysis/12b_multiplier/RTL/MUL_12b.v](../../Multiplier_area_analysis/12b_multiplier/RTL/MUL_12b.v#L1) |
| [MUL_3b_mapped](modules/MUL_3b_mapped.md) | 4 | [Multiplier_area_analysis/3b_multiplier/RC/MUL_3b_BIT3MUL.v](../../Multiplier_area_analysis/3b_multiplier/RC/MUL_3b_BIT3MUL.v#L6) |
| [MUL_3b_RTL](modules/MUL_3b_RTL.md) | 4 | [Multiplier_area_analysis/3b_multiplier/RTL/MUL_3b.v](../../Multiplier_area_analysis/3b_multiplier/RTL/MUL_3b.v#L1) |
| [MUL_4b_mapped](modules/MUL_4b_mapped.md) | 4 | [Multiplier_area_analysis/4b_multiplier/RC/MUL_4b_BIT4MUL.v](../../Multiplier_area_analysis/4b_multiplier/RC/MUL_4b_BIT4MUL.v#L6) |
| [MUL_4b_RTL](modules/MUL_4b_RTL.md) | 4 | [Multiplier_area_analysis/4b_multiplier/RTL/MUL_4b.v](../../Multiplier_area_analysis/4b_multiplier/RTL/MUL_4b.v#L1) |
| [mult_unsigned_GENERIC_REAL_formal](modules/mult_unsigned_GENERIC_REAL_formal.md) | 3 | [Multiplier_area_analysis/fv/MUL_12b/dp_info.v](../../Multiplier_area_analysis/fv/MUL_12b/dp_info.v#L1) |
| [mult_unsigned_GENERIC_formal](modules/mult_unsigned_GENERIC_formal.md) | 3 | [Multiplier_area_analysis/fv/MUL_12b/dp_info.v](../../Multiplier_area_analysis/fv/MUL_12b/dp_info.v#L1013) |

## 测试平台、接口与 program

| 模块 / 声明 | 端口数 | 源码 |
| --- | ---: | --- |
| [tb](modules/tb.md) | 0 | [sim/ben/top/tb.sv](../../sim/ben/top/tb.sv#L21) |
| [test](modules/test.md) | 0 | [sim/ben/top/test.sv](../../sim/ben/top/test.sv#L21) |
| [clk_vip_if](modules/clk_vip_if.md) | 0 | [sim/ben/vip/clk_vip/clk_vip_if.sv](../../sim/ben/vip/clk_vip/clk_vip_if.sv#L20) |
| [vip_dut_if](modules/vip_dut_if.md) | 10 | [sim/ben/vip/dut_vip/vip_dut_if.sv](../../sim/ben/vip/dut_vip/vip_dut_if.sv#L22) |
| [vip_dut_mon_if](modules/vip_dut_mon_if.md) | 25 | [sim/ben/vip/dut_vip/vip_dut_if.sv](../../sim/ben/vip/dut_vip/vip_dut_if.sv#L94) |
| [rst_vip_if](modules/rst_vip_if.md) | 0 | [sim/ben/vip/rst_vip/rst_vip_if.sv](../../sim/ben/vip/rst_vip/rst_vip_if.sv#L19) |

## 非端口模块文件

`config1.v` 定义宏，`filelist.f` 为编译文件表；UVM class/package、C 参考模型、综合脚本和报告不属于带硬件端口的 module。`clk_vip_if`、`rst_vip_if`、`tb` 和 `test` 的外部端口数为 0，页面说明其内部成员或启动事件。标准单元库中仅被例化、仓库未提供定义的 cell 不虚构端口契约。

## 当前关键参数

| 参数 | 值 |
| --- | ---: |
| `d` | 2 |
| `p` | 8 |
| `b` | 256 |
| `t` | 16 |
| `s` | 768 |
| `WEIGHT_D` | 4 |
| `NPE` | 1024 |
| `EDD_LAYER` | 4 |
| `ZERO_COUNT_NUM` | 15 |
| `Wiaddr` | 7 |
| `WEDA` | 4 |
| `PE_OUT` | 14 |
| `PE_BANK` | 16 |
| `CONFIG_BIT` | 36 |
| `WEIGHT_SRAM_ADDR` | 10 |
| `INPUT_SRAM_ADDR` | 9 |
| `EDA_SRAM_ADDR` | 9 |
| `EDA_SIGN_SRAM_SUB_ADDR` | 6 |
| `EDA_SIGN_BASE_ADDR` | 3 |
| `EDA_SRAM_IO` | 64 |

`NPE=1024` 与实际例化的 2048 个 Digit_ACC 不一致；面积/并行度统计应使用顶层生成实例数。

## 重建文档与图片

```sh
python3 docs/interfaces/tools/build_docs.py
npm ci --prefix docs/interfaces/tools
npm run render --prefix docs/interfaces/tools
python3 docs/interfaces/tools/validate_docs.py
```

生成器从 HDL 提取端口，语义与波形来自人工核对的 `reviewed_ports.py` 和 `reviewed_specs.py`；仅重新生成不能替代源码变更后的语义复核。解析器限定于本仓库的声明风格，遇到未知位宽表达式会报错。

工具依赖锁定在 `tools/package-lock.json`，运行时不需要在线图像服务。所有工具与图源都只服务文档，未修改 RTL 或原有仿真入口。
