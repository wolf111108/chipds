# MUL_12b：端口与时序

源码：[`Multiplier_area_analysis/12b_multiplier/RC/MUL_12b_BIT12MUL.v`](../../../Multiplier_area_analysis/12b_multiplier/RC/MUL_12b_BIT12MUL.v#L664-L701)；类别：`module`；分析基线：`eff876e`。

12bit×12bit 无符号乘法器，输出 24bit 寄存乘积。这是标准单元映射后版本，位宽固定。

## 论文对应

独立乘法器面积分析实验；用于背景面积对比，未在 Accelerator_top 中例化。

## 时钟、复位与接口约定

clk 上升沿采样；没有 reset、enable 或 valid。RTL 的 o<=a*b 在每个上升沿更新；网表以输出触发器实现同一寄存边界。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | 本模块时钟，上升沿采样；顶层实际时钟域见本页接口约定。 |
| `a` | input | ``[11:0]`` → 12 bit | unsigned | 乘法器无符号操作数 A；无使能，每个上升沿采样。 |
| `b` | input | ``[11:0]`` → 12 bit | unsigned | 乘法器无符号操作数 B；无使能，每个上升沿采样。 |
| `o` | output | ``[23:0]`` → 24 bit | unsigned | 寄存的无符号全精度乘积，宽度为两操作数位宽之和。 |

## 时序图与逐拍说明

### Registered multiply：每拍一个结果

第一列之前 o 为未知；数字例子适用于所有三种位宽。

![Registered multiply：每拍一个结果](../waves/MUL_12b_mapped.svg)

[可编辑 WaveDrom 源文件](../waves/MUL_12b_mapped.json)

E0 沿采样 a=2、b=3，沿后 o=6。E1 沿采样 3×1 得到 3。输入在一个采样沿之后改变，要等下一沿才能改变 o。横轴采用沿前输入/沿后输出约定，因此同列展示一个采样事务。

## 边界条件与代码差异

没有复位时，第一次有效时钟沿之前输出未定义。运行网表仿真需要相应 DFQ/组合标准单元库；本文没有声明网表时序或形式等价验证完成。

[返回模块索引](../README.md)
