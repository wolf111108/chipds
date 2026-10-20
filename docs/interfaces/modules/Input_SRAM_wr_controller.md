# Input_SRAM_wr_controller：端口与时序

源码：[`rtl/Input_SRAM_wr_controller.v`](../../../rtl/Input_SRAM_wr_controller.v#L23-L98)；类别：`module`；分析基线：`eff876e`。

把 200M 域输入组包 valid 同步到 1G 域，锁存数据并生成展宽写使能及地址更新脉冲。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

核心计算域 clk=clk_1G；上升沿采样、rst_n 低有效异步复位。波形采用边沿采样约定：I 为该沿之前的输入，O 为该沿之后的输出；内部 pre/post 标签同理。未画出的控制信号按图前提固定。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | 本模块时钟，上升沿采样；顶层实际时钟域见本页接口约定。 |
| `rst_n` | input | 标量 → 1 bit | unsigned | 低有效复位；寄存器通常异步清零，具体例外见本页。 |
| `SRAM_init` | input | 标量 → 1 bit | unsigned | 输入初始化阶段使能；weight_init_buffer 的同名端口在顶层连接 Weight_SRAM_init。 |
| `input_SRAM_init_finish` | input | 标量 → 1 bit | unsigned | 输入最后一组 BG/最后一段写入后的完成标志；离开输入初始化状态后清零。 |
| `sram_input_valid` | input | 标量 → 1 bit | unsigned | 输入组包计数沿前为 15 时寄存置 1；未额外检查该拍 sram_input_en。 |
| `input_SRAM_wr_data` | input | ``[256-1:0]`` → 256 bit | unsigned | 256bit 输入组包；供写控制器在同步 valid 上升沿采样。 |
| `input_SRAM_wr_en` | output | 标量 → 1 bit | unsigned | 输入 SRAM 写使能，内部单拍写请求展宽为 3 个 1G 周期。 |
| `input_counter_update` | output | 标量 → 1 bit | unsigned | 写请求的两拍延迟；与三拍写使能的最后一个周期重叠，供 Controller 更新地址。 |
| `input_SRAM_wr_data_sync` | output | ``[256-1:0]`` → 256 bit | unsigned | 1G 域锁存的 256bit 输入数据，采样条件为同步 valid 上升沿；无新脉冲时保持。 |

## 时序图与逐拍说明

### Write CDC：同步请求与三拍写使能

接收域 E0 前 valid 上升，宽数据 D 保持；SRAM_init=1、input_SRAM_init_finish=0。脉冲与写使能行均为沿后状态。

![Write CDC：同步请求与三拍写使能](../waves/Input_SRAM_wr_controller.svg)

[可编辑 WaveDrom 源文件](../waves/Input_SRAM_wr_controller.json)

E1 后同步 pulse=1；E2 消费该 pulse，锁存数据并置内部写请求。写使能在 E2/E3/E4 后为 1，外接 SRAM 在 E3/E4/E5 采样写。input_counter_update 在 E4 后为 1，Controller 在 E5 更新地址，SRAM 同沿仍使用旧地址。

## 边界条件与代码差异

- 数据寄存器只检查同步 pulse；写请求另外检查 SRAM_init 和 !input_SRAM_init_finish，因此写阶段之外也能锁存数据。
- 宽数据采用 bundled-data 方式，必须覆盖从原始 valid 到 E2 接收的时间；本模块没有逐 bit 同步。
- input_counter_update 才连接 Controller 的同名 input_SRAM_wr_en 端口。

[返回模块索引](../README.md)
