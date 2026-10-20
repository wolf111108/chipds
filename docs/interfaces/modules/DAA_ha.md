# DAA_ha：端口与时序

源码：[`rtl/DAA_ha.v`](../../../rtl/DAA_ha.v#L22-L29)；类别：`module`；分析基线：`eff876e`。

1bit 组合半加器，供 Digit_ACC 的部分积加法使用。

## 论文对应

论文 §III-B、图 5（PDF 第 3–4 页）：BG 取反、最低 BG 补偿、权重部分积和移位累加。

## 时钟、复位与接口约定

没有时钟、复位或握手；表中每列是不同稳定输入组合，输出在组合传播延迟后有效。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `a` | input | 标量 → 1 bit | unsigned | 半加器第一个 1bit 输入，组合逻辑。 |
| `cin` | input | 标量 → 1 bit | unsigned | 半加器第二个 1bit 输入，组合逻辑。 |
| `sum` | output | 标量 → 1 bit | unsigned | 半加器和：a XOR cin。 |
| `co` | output | 标量 → 1 bit | unsigned | 半加器进位：a AND cin。 |

## 时序图与逐拍说明

### Half adder：组合真值表

依次施加 a/cin=00、01、10、11。

![Half adder：组合真值表](../waves/DAA_ha.svg)

[可编辑 WaveDrom 源文件](../waves/DAA_ha.json)

sum=a XOR cin；co=a AND cin。图中横轴为测试向量序号，不表示时钟周期。

## 边界条件与代码差异

没有任何寄存器；不能把该模块计为一个流水级。

[返回模块索引](../README.md)
