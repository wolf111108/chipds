# mult_unsigned_GENERIC：端口与时序

源码：[`Multiplier_area_analysis/fv/MUL_12b/dp_info.v`](../../../Multiplier_area_analysis/fv/MUL_12b/dp_info.v#L1013-L1019)；类别：`module`；分析基线：`eff876e`。

12bit×12bit 无符号组合乘法子模块，输出 24bit。GENERIC 包装器只例化 GENERIC_REAL。

## 论文对应

独立乘法器面积/形式分析资料，未在加速器顶层例化。

## 时钟、复位与接口约定

没有时钟、复位或 valid；输入变化后经组合传播得到 Z。下图横轴是稳定输入向量序号。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `A` | input | ``[11:0]`` → 12 bit | unsigned | 12bit 无符号组合乘法操作数 A。 |
| `B` | input | ``[11:0]`` → 12 bit | unsigned | 12bit 无符号组合乘法操作数 B。 |
| `Z` | output | ``[23:0]`` → 24 bit | unsigned | 24bit 无符号组合乘积；无时钟、复位或 valid。 |

## 时序图与逐拍说明

### Combinational multiply：传播关系

示例 A/B 为 2/3、3/1、0/5。

![Combinational multiply：传播关系](../waves/mult_unsigned_GENERIC_formal.svg)

[可编辑 WaveDrom 源文件](../waves/mult_unsigned_GENERIC_formal.json)

Z=A*B；图不表示额外寄存级，也不宣称门级物理延迟为零。

## 边界条件与代码差异

mapped 版本依赖工艺标准单元；formal 版本属于验证产物。与 MUL_12b 的区别是没有输出触发器。

[返回模块索引](../README.md)
