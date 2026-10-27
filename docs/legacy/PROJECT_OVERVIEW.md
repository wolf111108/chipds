> 历史项目概览：迁移前的 README，原 ASIC/DAA 流程。当前入口见 [项目 README](../../README.md)。

# chipds

数字稀疏感知（digit-sparsity-aware）计算加速器 RTL，及其算法、验证与 ASIC 实现的相关资料。仓库包含 C 参考模型、Verilog 顶层设计、SystemVerilog/UVM 测试平台，以及用于综合、布局布线、时序与功耗分析的脚本和报告。

> **复现状态：** RTL 和示例输入数据均已提供，但原始的仿真与 ASIC 流程依赖商业 EDA 工具、工艺库以及仓库之外引用的文件。仓库中现成的 Makefile 和 Tcl 脚本需要针对新环境进行修改后才能运行。此处不声称已完成端到端复现。

## 设计概览

[`alg/src/C_rm.c`](../../alg/src/C_rm.c) 中的 C 参考模型描述了一个示例：8 个输入 token，每个含 768 个元素，与一个 768 × 256 的权重矩阵相乘。它实现了数字分解、稀疏感知地址生成、累加，并与直接矩阵乘法的结果进行比对。示例向量、权重、偏置以及期望输出数据位于 [`alg/src/`](../../alg/src) 下。

RTL 顶层为 [`rtl/Accelerator_top.v`](../../rtl/Accelerator_top.v)。它具有相互独立的 1 GHz 计算/控制时钟和 200 MHz 初始化时钟输入、串行配置与 SRAM 加载接口，以及带有效信号的 14 位 `Q_out` 结果输出。主数据通路为：

```text
输入与权重初始化 → SRAM/缓冲
              ↓
数字稀疏检测器 → 地址路由 / 数字选择
              ↓
       DAA / Digit_ACC 阵列
              ↓
          量化器 → Q_out
```

[`rtl/Controller.v`](../../rtl/Controller.v) 对配置、加载、计算与量化进行时序控制。[`rtl/Digit_Sparsity_Exploiting_Engine.v`](../../rtl/Digit_Sparsity_Exploiting_Engine.v) 连接数字稀疏检测器、两个地址路由器、数字缓冲与多路选择器。顶层例化了 16 个 `DAA` 模块，其内部使用 `Digit_ACC` 单元进行数字累加。SRAM 封装与存储器模型同样位于 [`rtl/`](../../rtl) 下。

仓库中的 [`rtl/config1.v`](../../rtl/config1.v) 定义了每个输入数字 `d=2` 位、`p=8` 路并行输入、每段 `t=16` 个元素、`s=768`、`b=256`、4 位权重数字，以及 36 位配置寄存器。这些描述的是当前仓库中检入的配置；并不表示支持任意的参数修改。

## 深入设计文档

- [新版项目实现规范：BSC + DSP packing + PoT quantizer](../spec_v2/INDEX.md)
- [RTL v2 核心实现、编译入口与本轮优化记录](../rtl_v2/OVERVIEW.md)：M00–M11 已完成实现与互连，基础静态检查通过，功能验收待本地完成
- [sim_v2：整机及 M01–M11 模块级 UVM、参考模型与回归入口](../verification/GUIDE.md)
- [C 参考模型：数据流、数值表示与验证边界](../C_MODEL_CN.md)
- [RTL 系统架构与设计细节](../RTL_ARCHITECTURE_CN.md)
- [VC709 DSP48E1 模型、INT4/INT8 packing 与独立验证](../DSP_PACKING_CN.md)
- [原设计模块端口定义与时序图（33 个模块、4 个接口、1 个 program）](../interfaces/INDEX.md)

## 仓库结构

| 路径 | 内容 |
| --- | --- |
| [`alg/`](../../alg) | C 参考模型、输入/权重测试数据，以及一个简单的构建 Makefile |
| [`rtl/`](../../rtl) | 加速器 RTL、配置宏、SRAM 封装与存储器模型 |
| [`sim/`](../../sim) | UVM 测试平台、`tc_00_000` 示例、VIP，以及仿真器 Makefile |
| [`rtl_v2/`](../../rtl_v2) | BSC + DSP + PoT 的完整 M00–M11 核心实现；含优化记录，功能验收待本地完成 |
| [`sim_v2/`](../../sim_v2) | 独立全设计/逐模块参考模型、UVM 测试、PoT/DSP 可移植回归与验证记录 |
| [`syn/`](../../syn) | Design Compiler 脚本、时序约束与历史报告 |
| [`PR/`](../../PR) | Innovus 布局布线 Tcl 脚本与设置文件 |
| [`PT_Power_sim/`](../../PT_Power_sim) | PrimeTime 时序/功耗脚本与历史报告 |
| [`Multiplier_area_analysis/`](../../Multiplier_area_analysis) | 独立的 3、4、12 位乘法器 RTL、映射后输出，以及面积/功耗/时序报告 |

## 上手入口

### C 参考模型

在仓库根目录下，使用 C 编译器并链接数学库进行编译，然后在 `alg/run` 中运行，以便模型中指向 `alg/src/*.txt` 的相对路径能够正确解析：

```sh
cd alg/run
gcc ../src/C_rm.c -lm -o test
./test
```

该模型使用仓库中检入的文本测试数据，包括 `8_input_tokens.txt`、`256_weight_columns.txt` 和 `768_bias.txt`。其 `UVM_RM_MODEL` 条件编译用于将 C 源码集成到测试平台中。`alg/run/Makefile` 也提供了构建目标；上面的命令将 `-lm` 放在源文件之后，符合常规的链接顺序约定。

### RTL 仿真

[`sim/run/Makefile`](../../sim/run/Makefile) 将 `irun` 定义为默认目标，并提供 `vcs` 目标。默认选择 `tc_00_000`；该测试会加载示例输入与权重文件，并通过 UVM 驱动设计。在准备好所需的仿真器/UVM 安装和工艺模型后，从 `sim/run` 调用该流程：

```sh
cd sim/run
make irun        # Cadence irun
# 或: make vcs   # Synopsys VCS
```

Makefile 引用了 `../tcbn28hpcbwp12t30p140.v`，该文件**未检入仓库**。请提供有授权的标准单元模型，或将 `LFILE` 改为可用的库。所包含的 SRAM 模型、仿真器选项和测试平台也需针对目标工具/版本进行检查。这些命令仅用于记录已有的目标；尚未在新环境中经过验证。

### ASIC 分析

综合 Tcl 入口为 [`syn/script/syn.tcl`](../../syn/script/syn.tcl)，时序与多工艺角（multi-corner）设置位于同一目录。[`PR/script/`](../../PR/script) 包含布局、时钟树、布线与电源规划脚本；[`PT_Power_sim/script/`](../../PT_Power_sim/script) 包含基于时间的功耗分析设置。[`syn/log/`](../../syn/log) 和 [`PT_Power_sim/rpt/`](../../PT_Power_sim/rpt) 保存的是历史报告，并非干净运行得到的当前测量结果。

这些流程绑定到原始的 TSMC 28 nm PDK、SRAM 宏，以及 `/home/zhyzhao/...`、`/sec/pdk/...` 等本地路径。此外，`syn/run/Makefile` 调用的是 `../scr/dc.tcl`，而检入的综合源文件位于 `syn/script/` 下；被引用的入口文件缺失。在尝试复现结果之前，需要先更新路径、脚本、库的访问权限以及工具设置。`rtl/filelist.f` 中的绝对路径在其他检出位置下也需要重新生成。

## 范围与来源

本仓库包含生成的网表/报告以及带有第三方版权声明的文件。检入的目录树中没有根级 `LICENSE` 文件。在复用或再分发之前，请查看相关文件中的声明，并确认您对 EDA 模型和 PDK 的使用权利。
