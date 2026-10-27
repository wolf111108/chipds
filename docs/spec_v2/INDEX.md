# BSC-DSP v2：可据此编写 Verilog 的实现规范

版本：**v1.1 / 2026-10-27 / RTL-STYLE 对齐修订**。这是一份新架构的实现合同，原 `rtl/`、`alg/`、`sim/` 保留作对照。M00–M11 核心代码及互连已实现；当前验收结果见 [验证记录](../verification/VALIDATION.md)，历史报告只对应各自版本；详见 [`docs/rtl_v2/OVERVIEW.md`](../rtl_v2/OVERVIEW.md) 和[实现优化记录](../rtl_v2/IMPLEMENTATION_NOTES.md)。既有 `rtl/dsp/` 四个算术模块保留接口/周期复用，类型与风格修订纳入本次检查。

本版保留论文的2bit BG、符号相关共享K跳过、双BSC准备/计算重叠和output-stationary累加；用DSP packing替代BPE局部乘法，用独立PoT quantizer实现输出数值转换，用明确的事务与所有权替代旧时序例外信号。

## 先读什么，写什么

| 顺序 | 文档 | 编码时回答的问题 |
| --- | --- | --- |
| 1 | [范围、数值和参数](00_SCOPE_NUMERICS.md) | 一次任务算什么？BG如何还原？哪些位宽是合法的？ |
| 2 | [架构与数据流](01_ARCHITECTURE.md) | 模块怎么连接？数据归谁保管？何时能复用bank？ |
| 3 | [接口、字段与存储布局](02_PROTOCOLS.md) | 每个握手传什么？位序、地址、背压和错误如何定义？ |
| 4 | [逐模块端口和实现职责](03_MODULES.md) | 每个Verilog文件有哪些端口、状态和旧代码参考？ |
| 5 | [状态机与逐拍示例](04_STATES_TIMING.md) | 各状态允许哪些传输？何时算完成？ |
| 6 | [PoT量化合同](05_QUANTIZER.md) | bias、指数、负数舍入和饱和的精确结果是什么？ |
| 7 | [验证复用与实施里程碑](06_VERIFICATION_REUSE.md) | 复用哪些C/UVM资产？每步怎样验收？ |
| 9 | [RTL 规范落实与边界时序](08_RTL_CONFORMANCE.md) | 哪些要求影响规格？接口周期、适用范围与验证证据如何闭合？ |
| 8 | [完整小例子与检查记录](07_WALKTHROUGH.md) | 从BG、地址、DSP到量化和输出的完整算例 |

[contracts.json](contracts.json) 提供关键参数、外部字段、模块列表和状态的机器可读清单；[quantizer_vectors.json](quantizer_vectors.json) 是PoT边界期望值。正文规定语义，JSON固定字段与取值；二者必须同步修改。任何改变数值含义、握手或存储格式的变更都增加 `spec_revision` 并更新对应测试。

## 本版冻结的决定

| 决定 | v1.1合同（线缆版本仍为1） |
| --- | --- |
| 任务粒度 | 一个输出tile，最多8 token×256输出通道，完整K归约；软件分解更大的M/N |
| 并发 | 一个活动job、一个累加context；两个BSC bank在job内重叠准备/发射 |
| 计算 | ACT4/6/8/10/12（默认8），完整signed W4/W8；2×2 packing；ACC32 |
| 稀疏 | 精确共享K跳过；最低BG按真实补偿后系数判断；支持关闭跳过作对照 |
| 量化 | per-channel bias32 + PoT exponent[-31,31]，RNE，Q4/Q8，zero-point=0 |
| 控制 | 所有核心模块单clk、同步高有效rst；跨时钟留在系统外壳 |
| 输出 | 单lane ready/valid，token优先、channel次序，完整坐标；接受末项才完成 |
| 实现语言 | 模块可用Verilog-2001扁平端口；验证可用SystemVerilog/UVM；不强制interface/package |
| 复用 | 保留DSP算术/周期复用；适配BSC检测/压缩、输入布局和验证意图；重写控制协议和量化 |

本版暂不启用论文SSS的p=8/p=64动态切换、IAG近似裁剪、非线性、DDR/PCIe控制器和多context交错。扩展位置已标注，它们不会作为隐含行为混入精确GEMM。`skip_enable=0`只关闭精确跳过，并不意味着已经实现论文dense-mode拓扑。

## 论文和代码基线

- 论文：Zhongyu Zhao等，*A 3.51 TOPS/mm² Transformer Accelerator Exploiting Bipolar Sparsity and Approximate Gating*，IEEE TCSI 2025，[DOI](https://doi.org/10.1109/TCSI.2025.3601717)。依据用户提供的10页accepted manuscript，重点§II、§III-A/B、图2–5，页2–4。
- 旧代码/接口文档基线：[`83bebb9`](https://github.com/wolf111108/chipds/tree/83bebb97aeac20fb1264628ca8e94fe997f9579b)。[论文与旧RTL差异](../interfaces/PAPER_RTL_MAPPING.md)。
- DSP核心基线：[`612d5bc`](https://github.com/wolf111108/chipds/tree/612d5bca62180cdec2674a972551e0824483c769)。[既有验证记录](../DSP_PACKING_CN.md)。

论文描述目标方法；旧RTL描述可参考的已有实现；本规范明确新项目的合同。PoT缩放、ready/valid协议、单任务约束和软件tile调度是本项目的工程选择，不归因于论文。

规范最初建议按 `pot_quantizer`、BSC纯组合检测/压缩、DSP算术和整机互连的顺序实现。当前实现位于 `rtl_v2/{control,memory,bsc,compute,output}`；可选系统外壳仍按 §01.7 单列，具体源码状态与编译入口以 `docs/rtl_v2/OVERVIEW.md` 为准。

## v1.1 变更边界

数值、字段位序、命令 version=1、bank 生命周期、MAC/量化周期保持。修订澄清 P 仅支持 2/4/8、事件有效条件、复位义务和组合边界预算；关闭过期验证门控。规范规则以 96 条逐项审查表为准，工具未执行项目标 OPEN。
