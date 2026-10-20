# ED_mux：端口与时序

源码：[`rtl/EAD_mux.v`](../../../rtl/EAD_mux.v#L22-L222)；类别：`module`；分析基线：`eff876e`。

选择两个 ITSB 分支的当前/历史项，按激活符号取反，再将 digit 和 sign 各复制 16 份。文件名为 EAD_mux.v。

## 论文对应

论文 §III-A、图 3–4（PDF 第 3 页）：BSC 的 tile 装载、符号相关稀疏检测、前缀计数及有效地址压缩。 论文 §III-B、图 5（PDF 第 3–4 页）：BG 取反、最低 BG 补偿、权重部分积和移位累加。

## 时钟、复位与接口约定

核心计算域 clk=clk_1G；上升沿采样、rst_n 低有效异步复位。波形采用边沿采样约定：I 为该沿之前的输入，O 为该沿之后的输出；内部 pre/post 标签同理。未画出的控制信号按图前提固定。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | 本模块时钟，上升沿采样；顶层实际时钟域见本页接口约定。 |
| `rst_n` | input | 标量 → 1 bit | unsigned | 低有效复位；寄存器通常异步清零，具体例外见本页。 |
| `poping0` | input | 标量 → 1 bit | unsigned | 分支 0 的有效地址弹出使能；受 EDN、等待状态、significance 边界和末段冻结屏蔽。 |
| `poping1` | input | 标量 → 1 bit | unsigned | 分支 1 的有效地址弹出使能；受 EDN、等待状态、significance 边界和末段冻结屏蔽。 |
| `first_load` | input | 标量 → 1 bit | unsigned | Engine 中 ITSB0_load &#124; ITSB1_load 的一拍延迟；控制切换首项历史/当前值选择。 |
| `ITSB0_ED_output` | input | ``[`d-1:0]`` → 2 bit | unsigned | ITSB0 的原始 2bit 寄存 BG；ED_mux 按同分支 sign 取反/直通。 |
| `ITSB0_sign` | input | 标量 → 1 bit | unsigned | ITSB0 输出 BG 对应的完整激活符号。 |
| `ITSB1_ED_output` | input | ``[`d-1:0]`` → 2 bit | unsigned | ITSB1 的原始 2bit 寄存 BG；ED_mux 按同分支 sign 取反/直通。 |
| `ITSB1_sign` | input | 标量 → 1 bit | unsigned | ITSB1 输出 BG 对应的完整激活符号。 |
| `ITSB_output_select` | input | 标量 → 1 bit | unsigned | 0 选 ITSB0，1 选 ITSB1；还需结合异常控制选择当前或历史输出。 |
| `EDN1_Exception` | input | 标量 → 1 bit | unsigned | EDN_e==1 的电平，用于首项选择分支。 |
| `Wait1_Exception` | input | 标量 → 1 bit | unsigned | EDN_e==4 且 weight_load0/1 有效时置位；延迟一拍后选择历史 digit/地址。 |
| `ED_output` | output | ``[16*`d-1:0]`` → 32 bit | unsigned | 经原激活符号选择原 BG 或逐位取反 BG，再寄存并复制 16 份；每份 2bit，尚未 +1。 |
| `sign_output` | output | ``[16-1:0]`` → 16 bit | unsigned | 与所选 digit 配套的完整激活符号；ED_mux 中复制为 16 份。 |

## 时序图与逐拍说明

### ED mux：当前项与等待例外

选择分支 0，first_load=0。E0 的 poping0 把原 BG=10/sign=1 的变换值 01 保存到历史寄存器。

![ED mux：当前项与等待例外](../waves/ED_mux.svg)

[可编辑 WaveDrom 源文件](../waves/ED_mux.json)

E0 输出当前变换值 01，并保存历史 01。E1 Wait1_Exception 输入为 1，但延迟标志尚未生效，仍输出当前 10。E2 延迟标志为 1，输出历史 01。E3 恢复当前 11。每个输出都复制 16 份。

## 边界条件与代码差异

- 分支选择后优先级：Wait1_Exception_d1→历史；否则 poping_d1→当前；否则 first_load && EDN1_Exception→当前；否则 first_load→历史；其余→当前。
- 历史寄存器在原始 poping 高时采样沿前 ITSB 输出。输出复制寄存器每拍更新，模块没有 valid 输出。
- 变换值为 sign?~raw_bg:raw_bg，范围 0..3；最低 BG 的 +1 在 Digit_ACC 中完成。

[返回模块索引](../README.md)
