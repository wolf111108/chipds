# quantizer：端口与时序

源码：[`rtl/quantizer.v`](../../../rtl/quantizer.v#L23-L137)；类别：`module`；分析基线：`eff876e`。

锁存 2048 个 14bit 累加槽，再串行移位输出；当前实现没有算术量化。

## 论文对应

论文 §II、图 2（PDF 第 2 页）的系统连接。串行初始化/握手端口属于本仓库实现细节，论文未给出逐端口协议。

## 时钟、复位与接口约定

clk=clk_200M；rst_n 低有效异步清零。out_valid 经过一个寄存器；hand_shake=(~quantization_out)&out_valid_sync。图中 D_i 表示输入总线第 i 个 14bit 槽。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | clk_200M，上升沿采样；out_valid 来自计算域。 |
| `rst_n` | input | 标量 → 1 bit | unsigned | 低有效复位；寄存器通常异步清零，具体例外见本页。 |
| `output_from_DAA` | input | ``[`p*`PE_OUT*`b-1:0]`` → 28672 bit | unsigned | 2048 个 14bit PE 槽位；握手时整条 28672bit 总线并行锁存。 |
| `out_valid` | input | 标量 → 1 bit | unsigned | 计算域结果就绪电平；quantizer 内仅打一拍后与 ready 相与，结果总线应保持至握手。 |
| `hand_shake_d1` | output | 标量 → 1 bit | unsigned | hand_shake 的寄存输出；与 quantization_register 装载发生在同一接收沿。 |
| `quantization_out` | output | 标量 → 1 bit | unsigned | quantizer 串行读出状态标志；与 Q_out 的首尾有效关系见本页边界时序，不能直接视为已对齐的数据 valid。 |
| `Q_out` | output | ``[`PE_OUT-1:0]`` → 14 bit | unsigned | 14 bit 串行结果字；保持原累加位模式，当前模块没有缩放、舍入或饱和。 |

## 时序图与逐拍说明

### Quantizer start：接收与首个结果

E0 前空闲；out_valid 在 E0 前变高，output_from_DAA 保持 D0..D2047，E1 后上游撤销 out_valid。

![Quantizer start：接收与首个结果](../waves/quantizer_1.svg)

[可编辑 WaveDrom 源文件](../waves/quantizer_1.json)

E0 同步 out_valid；E1 消费 hand_shake、锁存整个结果向量、置 quantization_out=1 和 hand_shake_d1=1，此时 Q_out 仍为 0。E2 才输出 D0，之后逐拍输出 D1、D2。

### Quantizer end：最后一项与 valid 边界

此前已连续读出；out_valid_sync 已归零。E0 沿前 counter=1021。

![Quantizer end：最后一项与 valid 边界](../waves/quantizer_2.svg)

[可编辑 WaveDrom 源文件](../waves/quantizer_2.json)

E0/E1 后输出 D1021/D1022，quantization_out 仍为 1。E2 沿前 counter=1023：输出 D1023，同时 counter 回 0、quantization_out 清 0。E3 Q_out 清零。因此 post-edge 观察下数据有效窗口比 quantization_out 晚一拍。

## 边界条件与代码差异

- 实际只推进 1024 次，尽管寄存器装入 2048 个槽；单次事务未读出高半部分。
- 数据/valid 的首尾错拍是实际赋值顺序产生的行为；消费端必须明确采用哪一拍，建议在后续 RTL 修改中统一有效信号与数据。
- out_valid 若一直保持到读出结束，空闲后会再次握手。Controller 应在接收到 hand_shake_d1 后撤销结果就绪。
- out_valid 只有一级寄存，宽总线跨域直接锁存；本图未给出 CDC 可靠性证明。

[返回模块索引](../README.md)
