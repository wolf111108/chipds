# EDN_generator：端口与时序

源码：[`rtl/EDA_generator.v`](../../../rtl/EDA_generator.v#L23-L72)；类别：`module`；分析基线：`eff876e`。

在分支 compute_finish 沿将稀疏数转换为有效地址数；文件名为 EDA_generator.v。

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
| `ITSB0_compute_finish` | input | 标量 → 1 bit | unsigned | 分支 0 当前 compute 阶段完成；在相应上升沿允许 EDN 锁存已准备的下一组计数。 |
| `ITSB1_compute_finish` | input | 标量 → 1 bit | unsigned | 分支 1 当前 compute 阶段完成；在相应上升沿允许 EDN 锁存已准备的下一组计数。 |
| `Digit_sparsity0` | input | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 分支 0 的稀疏位置总数，0..16；对应 ITSB0_load 沿锁存；复位值 16。 |
| `Digit_sparsity1` | input | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 分支 1 的稀疏位置总数，0..16；对应 ITSB1_load 沿锁存；复位值 16。 |
| `EDN0` | output | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 分支 0 的有效地址个数，0..16；EDN_generator 在对应 compute_finish 沿锁存 16-Digit_sparsity。 |
| `EDN1` | output | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 分支 1 的有效地址个数，0..16；EDN_generator 在对应 compute_finish 沿锁存 16-Digit_sparsity。 |

## 时序图与逐拍说明

### EDN latch：有效个数更新

图示分支 0；分支 1 具有独立相同逻辑。复位后 EDN0=0。

![EDN latch：有效个数更新](../waves/EDN_generator.svg)

[可编辑 WaveDrom 源文件](../waves/EDN_generator.json)

E0 没有 finish，EDN 保持 0。E1 消费稀疏数 11 得到 EDN=5。E2 稀疏数变为 16 但没有 finish，仍保持 5。E3 更新为 0。合法范围 0..16 内运算等价于 16-sparsity。

## 边界条件与代码差异

RTL 通过 `{sparsity[4],~sparsity[3:0]}+1` 的 5bit 截断实现换算；没有 load/valid 端口。实际有效项数包含 0 和 16，Controller 中“数量减一”的旧注释不应作为接口定义。

[返回模块索引](../README.md)
