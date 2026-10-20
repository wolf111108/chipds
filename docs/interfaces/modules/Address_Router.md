# Address_Router：端口与时序

源码：[`rtl/Address_Router.v`](../../../rtl/Address_Router.v#L1-L280)；类别：`module`；分析基线：`eff876e`。

四层组合地址压缩网络加一个 16×4bit 并行装载/串行弹出 FIFO。

## 论文对应

论文 §III-A、图 3–4（PDF 第 3 页）：BSC 的 tile 装载、符号相关稀疏检测、前缀计数及有效地址压缩。

## 时钟、复位与接口约定

核心计算域 clk=clk_1G；上升沿采样、rst_n 低有效异步复位。波形采用边沿采样约定：I 为该沿之前的输入，O 为该沿之后的输出；内部 pre/post 标签同理。未画出的控制信号按图前提固定。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | 本模块时钟，上升沿采样；顶层实际时钟域见本页接口约定。 |
| `rst_n` | input | 标量 → 1 bit | unsigned | 低有效复位；寄存器通常异步清零，具体例外见本页。 |
| `effective_addr_in` | input | ``[`EDD_LAYER*`t-1:0]`` → 64 bit | unsigned | 16 个 4 bit 子地址，通常为 {15,14,...,0}；由四层组合网络按稀疏前缀数压缩。 |
| `Zero_counter_in` | input | ``[`EDD_LAYER * `ZERO_COUNT_NUM -1 : 0]`` → 60 bit | unsigned | 15 个 4 bit 稀疏前缀计数；槽 j 为地址 0..j 的稀疏项数，j=0..14。 |
| `D_left_most` | input | 标量 → 1 bit | unsigned | 第 15 个段内位置是否所有 token 均稀疏，1 表示该项应被剔除。 |
| `poping` | input | 标量 → 1 bit | unsigned | 地址消费/按 EDA 选取 digit 的使能；取沿前队头，沿后 FIFO 移位或 ITSB 输出更新。 |
| `freezing` | input | 标量 → 1 bit | unsigned | 高有效保持；Address_Router 中低于 FIFO 装载优先级，ITSB 中低于 poping_finish 优先级。 |
| `EDA_FIFO_loading` | input | 标量 → 1 bit | unsigned | 高有效 FIFO 并行装载；覆盖冻结/弹出操作。 |
| `effective_addr_out` | output | ``[`EDD_LAYER-1:0]`` → 4 bit | unsigned | 地址 FIFO 最低 4 bit 当前队头；没有独立 valid，必须结合 EDN/poping 使用。 |

## 时序图与逐拍说明

### Address FIFO：装载、弹出、冻结

压缩结果的有效地址依次为 2、5、9，EDN=3；图示仅展示有效项。

![Address FIFO：装载、弹出、冻结](../waves/Address_Router.svg)

[可编辑 WaveDrom 源文件](../waves/Address_Router.json)

E0 装载完成后队头为 2。E1 消费沿前 2，沿后队头变 5。E2 冻结使队头保持。E3 消费 5，沿后变 9。E4 同时 load/pop 时装载优先，直接换到新队列头 1。

## 边界条件与代码差异

- 优先级：复位→EDA_FIFO_loading→freezing→poping→保持。四层路由是组合逻辑，共享一个 FIFO 装载寄存级。
- poping 移动槽 0..14，最高槽 15 没有填零赋值，会保留旧值。因此必须由 EDN 限制读取次数。
- 子地址 0 是合法有效地址；输出值 0 不能充当 empty 标志。

[返回模块索引](../README.md)
