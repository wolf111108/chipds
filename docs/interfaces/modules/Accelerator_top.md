# Accelerator_top：端口与时序

源码：[`rtl/Accelerator_top.v`](../../../rtl/Accelerator_top.v#L22-L896)；类别：`module`；分析基线：`eff876e`。

芯片顶层：连接两时钟域、串行初始化接口、输入/符号/权重 SRAM、BSC、16 个 DAA 和结果读出。实际例化 16×8×16=2048 个 Digit_ACC。

## 论文对应

论文 §II、图 2（PDF 第 2 页）的系统连接。串行初始化/握手端口属于本仓库实现细节，论文未给出逐端口协议。

## 时钟、复位与接口约定

clk_1G 驱动 Controller、BSC、SRAM、DAA；clk_200M 驱动两个 init_buffer 与 quantizer。rst_n_1G 经三级 rst_sync 释放；rst_n_200M 直接使用。两域之间采用控制同步加宽数据保持协议；没有顶层 ready/valid 总线。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk_1G` | input | 标量 → 1 bit | unsigned | 计算/控制域时钟；名称给出设计目标，时序图以周期计。 |
| `rst_n_1G` | input | 标量 → 1 bit | unsigned | 计算域外部低有效复位，经 rst_sync 后供核心逻辑使用。 |
| `clk_200M` | input | 标量 → 1 bit | unsigned | 初始化组包和结果串行读出时钟。 |
| `rst_n_200M` | input | 标量 → 1 bit | unsigned | 200M 域低有效复位，直接供初始化缓冲和 quantizer 使用。 |
| `ena` | input | 标量 → 1 bit | unsigned | 总启动电平；Controller 经过两级同步，低电平使状态机返回 IDLE。 |
| `config_valid` | input | 标量 → 1 bit | unsigned | 串行配置请求电平；经三级移位的第 1/2 位形成上升沿脉冲，每个脉冲接收 1 bit。 |
| `config_value` | input | 标量 → 1 bit | unsigned | 串行配置数据；在 config_valid_shake_pulse 被时钟采样时移入 General_config[0]，36 bit 按高位先发。 |
| `sram_input_en` | input | 标量 → 1 bit | unsigned | 16 bit 组包写使能；每个有效上升沿写当前 16 bit 槽位。末槽必须同时有效，详见组包边界。 |
| `input_SRAM_init_data` | input | ``[16-1:0]`` → 16 bit | unsigned | 输入初始化数据，16 次传输依次填充 [16*i+:16]，i=0..15。 |
| `weight_SRAM_init_data` | input | ``[16-1:0]`` → 16 bit | unsigned | 权重初始化数据，16 次传输依次填充 [16*i+:16]，i=0..15。 |
| `config_ack` | output | 标量 → 1 bit | unsigned | config_valid_sync[1] 的电平回显；它确认单次配置请求的同步状态。 |
| `quantization_out` | output | 标量 → 1 bit | unsigned | quantizer 串行读出状态标志；与 Q_out 的首尾有效关系见本页边界时序，不能直接视为已对齐的数据 valid。 |
| `Q_out` | output | ``[14-1:0]`` → 14 bit | unsigned | 14 bit 串行结果字；保持原累加位模式，当前模块没有缩放、舍入或饱和。 |

## 时序图与逐拍说明

### Config CDC：单个配置 bit 的接收

ena 已同步为 1；config_valid 在 E0 前变高，config_value=B 在 E0 至 E2 保持。图中的 pulse 是同步寄存器更新后的组合值。

![Config CDC：单个配置 bit 的接收](../waves/Accelerator_top.svg)

[可编辑 WaveDrom 源文件](../waves/Accelerator_top.json)

E0：第一级采样请求。E1：sync[1]=1，因此 config_ack=1、pulse=1。E2：General_config 才按沿前 pulse 移入 B，同时 pulse 归零。每次请求应经历拉高/确认/拉低/确认的完整过程。初始第一个脉冲还使 IDLE→CONFIG；随后 35 个脉冲填完 36bit。

## 边界条件与代码差异

- 处理阶段顺序：配置→权重初始化（mode=1 可跳过）→输入初始化→双缓冲计算→按 significance 握手读出。初始化和计算时长取决于配置、输入 valid 与 EDN。
- input SRAM 为 2×512×128bit；符号 SRAM 为 2×512×64bit；weight SRAM 为 8×1024×128bit。
- 输入组包、权重组包的逐拍协议分别见 [input_init_buffer](input_init_buffer.md)、[weight_init_buffer](weight_init_buffer.md)。
- 计算接口见 [Engine](Digit_Sparsity_Exploiting_Engine.md)、[DAA](DAA.md)；输出边界见 [quantizer](quantizer.md)。
- 论文的 SSS pre-scan、p=64 dense mode、IAG 及非线性单元，在该顶层未完整例化。不能把论文图 7 的调度周期直接套到此顶层。

[返回模块索引](../README.md)
