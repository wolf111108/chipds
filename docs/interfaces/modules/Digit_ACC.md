# Digit_ACC：端口与时序

源码：[`rtl/Digit_ACC.v`](../../../rtl/Digit_ACC.v#L1-L152)；类别：`module`；分析基线：`eff876e`。

2bit BG 与 4bit 权重 digit 的手工部分积逻辑，包含一个 7bit 结果寄存器和一个 14bit 累加寄存器。

## 论文对应

论文 §III-B、图 5（PDF 第 3–4 页）：BG 取反、最低 BG 补偿、权重部分积和移位累加。

## 时钟、复位与接口约定

核心计算域 clk=clk_1G；上升沿采样、rst_n 低有效异步复位。波形采用边沿采样约定：I 为该沿之前的输入，O 为该沿之后的输出；内部 pre/post 标签同理。未画出的控制信号按图前提固定。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | 本模块时钟，上升沿采样；顶层实际时钟域见本页接口约定。 |
| `rst_n` | input | 标量 → 1 bit | unsigned | 低有效复位；寄存器通常异步清零，具体例外见本页。 |
| `input_digit` | input | ``[`d-1:0]`` → 2 bit | unsigned | 2bit 已取反/直通 BG；signbit=1 且 last_digit=1 时内部形成 3bit 的 digit+1。 |
| `signbit` | input | 标量 → 1 bit | unsigned | 完整激活的符号；DAA 中 signbit[i] 对应 token i，Digit_ACC 中用于补偿与结果取负。 |
| `last_digit` | input | 标量 → 1 bit | unsigned | 当前 significance 为最后一组的电平；与负激活 sign 相与触发最低 BG 的 +1 补偿。 |
| `MS_Dw` | input | 标量 → 1 bit | unsigned | 最高权重 digit 标志；为 1 时 weight[3] 按负权解释，为 0 时 4 bit digit 按无符号解释。 |
| `compute_en` | input | 标量 → 1 bit | unsigned | 累加使能；Controller 为 (ITSB0_compute &#124; ITSB1_compute) & second_round_bubble；在 Digit_ACC 中使能旧 out 累加。 |
| `quantizer_hand_shake` | input | 标量 → 1 bit | unsigned | 高有效同步清 acc_out，优先于 compute_en；内部乘积寄存器 out 仍每拍更新。 |
| `weight` | input | ``[`WEIGHT_D-1:0]`` → 4 bit | signed | 4bit 权重 digit；声明 signed，实际部分积解释由 MS_Dw 决定。 |
| `acc_out` | output | ``[`PE_OUT-1:0]`` → 14 bit | signed | 14bit signed 累加寄存器；握手清零优先于 compute_en；溢出按 14bit 截断。 |

## 时序图与逐拍说明

### Digit MAC：乘积寄存与累加

正激活 signbit=0，last_digit=0，MS_Dw=0，weight=3；E0 前 out=0、acc=0。

![Digit MAC：乘积寄存与累加](../waves/Digit_ACC.svg)

[可编辑 WaveDrom 源文件](../waves/Digit_ACC.json)

E0 将 digit=1 的结果 3 存入 out；E1 累加旧 out=3，同时存入新结果 6。E2 compute_en=0，acc 保持，但 out 继续更新为 9。E3 累加旧 out=9，acc=12。E4 握手清零优先于 compute_en。

## 边界条件与代码差异

- 输入在 E_n 被采样生成 out 后，最早在 E_(n+1) 且 compute_en=1 时进入 acc_out；compute_en 对应旧 out。
- ifadd1=last_digit & signbit；input_digit_add1 是 3bit，取值可达 4。符号恢复在 out<=±result。
- 权重部分积解释由 MS_Dw 决定；当前门级算术未在本文做穷举等价验证，公式层面的期望乘积与具体加法器实现应分别验证。
- 只执行 acc_out+out，未包含 BG 位权左移、完整 INT8 权重重建或饱和；14bit 溢出截断。

[返回模块索引](../README.md)
