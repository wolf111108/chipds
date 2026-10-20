# DAA：端口与时序

源码：[`rtl/DAA.v`](../../../rtl/DAA.v#L22-L239)；类别：`module`；分析基线：`eff876e`。

8 token×16 输出列的 Digit_ACC 阵列；输入 BG 沿行广播、4bit 权重沿列广播。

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
| `compute_en` | input | 标量 → 1 bit | unsigned | 累加使能；Controller 为 (ITSB0_compute &#124; ITSB1_compute) & second_round_bubble；在 Digit_ACC 中使能旧 out 累加。 |
| `signbit` | input | ``[`p-1:0]`` → 8 bit | unsigned | 完整激活的符号；DAA 中 signbit[i] 对应 token i，Digit_ACC 中用于补偿与结果取负。 |
| `last_digit` | input | 标量 → 1 bit | unsigned | 当前 significance 为最后一组的电平；与负激活 sign 相与触发最低 BG 的 +1 补偿。 |
| `quantizer_hand_shake` | input | 标量 → 1 bit | unsigned | quantizer 已接收结果的握手；Controller 对其同步并检测上升沿，DAA 延迟一拍后清累加器。 |
| `MS_Dw` | input | 标量 → 1 bit | unsigned | 最高权重 digit 标志；为 1 时 weight[3] 按负权解释，为 0 时 4 bit digit 按无符号解释。 |
| `input_digit_p0` | input | ``[`d-1:0]`` → 2 bit | unsigned | token 0 的已取反/直通 2bit BG，广播给该 token 的 16 个 Digit_ACC。 |
| `input_digit_p1` | input | ``[`d-1:0]`` → 2 bit | unsigned | token 1 的已取反/直通 2bit BG，广播给该 token 的 16 个 Digit_ACC。 |
| `input_digit_p2` | input | ``[`d-1:0]`` → 2 bit | unsigned | token 2 的已取反/直通 2bit BG，广播给该 token 的 16 个 Digit_ACC。 |
| `input_digit_p3` | input | ``[`d-1:0]`` → 2 bit | unsigned | token 3 的已取反/直通 2bit BG，广播给该 token 的 16 个 Digit_ACC。 |
| `input_digit_p4` | input | ``[`d-1:0]`` → 2 bit | unsigned | token 4 的已取反/直通 2bit BG，广播给该 token 的 16 个 Digit_ACC。 |
| `input_digit_p5` | input | ``[`d-1:0]`` → 2 bit | unsigned | token 5 的已取反/直通 2bit BG，广播给该 token 的 16 个 Digit_ACC。 |
| `input_digit_p6` | input | ``[`d-1:0]`` → 2 bit | unsigned | token 6 的已取反/直通 2bit BG，广播给该 token 的 16 个 Digit_ACC。 |
| `input_digit_p7` | input | ``[`d-1:0]`` → 2 bit | unsigned | token 7 的已取反/直通 2bit BG，广播给该 token 的 16 个 Digit_ACC。 |
| `weight_row` | input | ``[`WEIGHT_D*`PE_BANK-1:0]`` → 64 bit | unsigned | 16 个 4bit 权重 digit，列 j 为 [j*4+:4]，每列共享给 8 个 token。 |
| `output_row` | output | ``[`p*`PE_OUT*`PE_BANK-1:0]`` → 1792 bit | unsigned | 8×16 个 14bit 累加结果；token i/列 j 为 [(i*16+j)*14+:14]。总线声明 unsigned，槽内保留补码位模式。 |

## 时序图与逐拍说明

### DAA enable：控制打一拍

signbit=0、last_digit/MS_Dw 保持 0；weight_row 的示例列为 3。图示一个 PE，E0 前累加为 0。

![DAA enable：控制打一拍](../waves/DAA.svg)

[可编辑 WaveDrom 源文件](../waves/DAA.json)

E0 输入 digit=1、compute_en=1：子 PE 寄存乘积 3，DAA 同时把使能存为 1。E1 子 PE 使用旧 compute_en_d1 累加乘积 3。E1 的外部使能为 0，使 E2 保持。E3 使用 E2 的使能累加 E2 乘积 9。

## 边界条件与代码差异

- compute_en、last_digit、MS_Dw、quantizer_hand_shake 都在 DAA 内打一拍；digit、signbit 和 weight_row 直接接子 PE。
- 因此模式/最低 BG 控制必须在目标 digit 被子 PE 采样前一拍到达；不能把所有 DAA 输入假设为天然同拍对齐。
- 输出映射 `(token*16+column)*14+:14`；16 个顶层 DAA 合计输出 28672bit。
- 外部握手在 E_n 被 DAA 延迟，子 PE 在 E_(n+1) 清 acc。

[返回模块索引](../README.md)
