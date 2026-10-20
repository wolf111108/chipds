# ITSB：端口与时序

源码：[`rtl/ITSB.v`](../../../rtl/ITSB.v#L23-L148)；类别：`module`；分析基线：`eff876e`。

存储一个 token 的 16 个原始 2bit BG 和符号，并按 EDA 寄存选出一项。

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
| `ITSB_load` | input | 标量 → 1 bit | unsigned | 高有效锁存本 token 的 16 个 BG 和 16 个 sign；与 poping 同拍时选数读取旧缓冲。 |
| `poping` | input | 标量 → 1 bit | unsigned | 地址消费/按 EDA 选取 digit 的使能；取沿前队头，沿后 FIFO 移位或 ITSB 输出更新。 |
| `freezing` | input | 标量 → 1 bit | unsigned | 高有效保持；Address_Router 中低于 FIFO 装载优先级，ITSB 中低于 poping_finish 优先级。 |
| `poping_finish` | input | 标量 → 1 bit | unsigned | 高有效清除 ITSB 的 digit 和 sign 输出，优先于 freezing 和 poping。 |
| `ITS_from_SRAM` | input | ``[`d*`t-1:0]`` → 32 bit | unsigned | 输入 BG tile；token i、段内 k 的原始 BG 位于 [(i*16+k)*2+:2]；单 token ITSB 使用 [k*2+:2]。 |
| `sign_input` | input | ``[`t-1:0]`` → 16 bit | unsigned | 本 token 的 16 个完整激活符号；sign_input[k] 对应 ITS_from_SRAM[k*2+:2]。 |
| `EDA` | input | ``[`WEDA-1:0]`` → 4 bit | unsigned | 4 bit 段内有效位置 k，范围 0..15；poping 沿采样。 |
| `ED_to_DAA` | output | ``[`d-1:0]`` → 2 bit | unsigned | ITSB 寄存输出的原始 2bit BG；取反在后续 ED_mux 完成。 |
| `sign_output` | output | 标量 → 1 bit | unsigned | 与所选 digit 配套的完整激活符号；ED_mux 中复制为 16 份。 |

## 时序图与逐拍说明

### ITSB：load、pop、freeze、finish

tile A 的 k=2 为 (BG=01,sign=0)，k=5 为 (BG=10,sign=1)。E0 前输出为 0。

![ITSB：load、pop、freeze、finish](../waves/ITSB.svg)

[可编辑 WaveDrom 源文件](../waves/ITSB.json)

E0 只装载 tile。E1 按 EDA=2 输出 01/0。E2 freezing=1 保持旧输出；E3 输出 k=5。E4 poping_finish=1 清除输出，即使 freezing 和 poping 同时为 1。

## 边界条件与代码差异

load 与 pop 独立：同拍 load+pop 会装载新 tile，同时按旧 ITS/sign_reg 选出 digit。输出优先级为复位→poping_finish→freezing→poping→保持。这里不进行负数取反。

[返回模块索引](../README.md)
