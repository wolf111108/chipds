# digit_sparsity_detector：端口与时序

源码：[`rtl/digit_sparsity_detector.v`](../../../rtl/digit_sparsity_detector.v#L22-L345)；类别：`module`；分析基线：`eff876e`。

并行检测 8×16 个 BG，输出两缓冲对应的稀疏前缀计数、总数和符号。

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
| `p_ITSs` | input | ``[`p * `d * `t-1:0]`` → 256 bit | unsigned | 8×16×2bit 原始 BG tile，token i/k 对应 [(i*16+k)*2+:2]。 |
| `ITSB0_load` | input | 标量 → 1 bit | unsigned | 分支 0 BG/符号装载脉冲；同时更新检测器的该分支稀疏统计。 |
| `ITSB1_load` | input | 标量 → 1 bit | unsigned | 分支 1 BG/符号装载脉冲；同时更新检测器的该分支稀疏统计。 |
| `EDA0_SRAM_sign` | input | ``[`EDA_SRAM_IO-1:0]`` → 64 bit | unsigned | 第 0 片 EDA SRAM 的 64bit 符号读数据；两片拼接为 128bit，片 0 为低半。 |
| `EDA1_SRAM_sign` | input | ``[`EDA_SRAM_IO-1:0]`` → 64 bit | unsigned | 第 1 片 EDA SRAM 的 64bit 符号读数据；两片拼接为 128bit，片 0 为低半。 |
| `MSD_processing` | input | 标量 → 1 bit | unsigned | 最高 significance 的符号提取标志；RTL 额外排除最后两个 input segment，精确公式见 Controller。 |
| `data_wt_to_EDA0_SRAM` | output | ``[`EDA_SRAM_IO-1:0]`` → 64 bit | unsigned | MSD_processing 时输出 p_sign 的第 0 个 64bit 分片，其他情况下为 0；由外部写使能采样。 |
| `data_wt_to_EDA1_SRAM` | output | ``[`EDA_SRAM_IO-1:0]`` → 64 bit | unsigned | MSD_processing 时输出 p_sign 的第 1 个 64bit 分片，其他情况下为 0；由外部写使能采样。 |
| `Zero_counter0` | output | ``[`EDD_LAYER * `ZERO_COUNT_NUM -1 : 0]`` → 60 bit | unsigned | 分支 0 的 15×4bit 稀疏前缀计数；对应 load 沿更新，其余时间保持。 |
| `Zero_counter1` | output | ``[`EDD_LAYER * `ZERO_COUNT_NUM -1 : 0]`` → 60 bit | unsigned | 分支 1 的 15×4bit 稀疏前缀计数；对应 load 沿更新，其余时间保持。 |
| `D_left_most0` | output | 标量 → 1 bit | unsigned | 分支 0 最左位置 k=15 的稀疏标志，随前缀计数一起锁存。 |
| `D_left_most1` | output | 标量 → 1 bit | unsigned | 分支 1 最左位置 k=15 的稀疏标志，随前缀计数一起锁存。 |
| `Digit_sparsity0` | output | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 分支 0 的稀疏位置总数，0..16；对应 ITSB0_load 沿锁存；复位值 16。 |
| `Digit_sparsity1` | output | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 分支 1 的稀疏位置总数，0..16；对应 ITSB1_load 沿锁存；复位值 16。 |
| `p_sign` | output | ``[`p*`t-1:0]`` → 128 bit | unsigned | 组合符号总线；token i/k 位于 [i*16+k]。load 及其后一拍有效：MSD 时取原 BG 高位，否则读两片 EDA SRAM；其余时间为 0。 |

## 时序图与逐拍说明

### Sparsity detect：分支独立锁存

MSD_processing=0；符号 SRAM 数据与 tile 同时稳定。tile A 有 11 个全 token 稀疏位置，tile B 有 16 个。

![Sparsity detect：分支独立锁存](../waves/digit_sparsity_detector.svg)

[可编辑 WaveDrom 源文件](../waves/digit_sparsity_detector.json)

E0 装载分支 0：同沿锁存 A 的前缀计数及总稀疏数 11。E2 装载分支 1：锁存 B 的总稀疏数 16。未被装载的分支保持。p_sign 为组合值，在 load 或上一拍 load 存在时有效，空闲后清零。

## 边界条件与代码差异

- D[token,k]=1 当正数原 BG 为 00 或负数原 BG 为 11；D_reg[k] 是跨 8 token 的 AND，1 表示可跳过。
- Zero_counter[j*4+:4]=sum(D_reg[0..j])，j=0..14；D_left_most=D_reg[15]；Digit_sparsity 为全部 16 项之和。两路 load 同时有效时分支 0 优先。
- 寄存计数在 load 沿即更新；不要把论文 C1/C2/C3 三阶段机械地分配为本模块三个寄存级。
- 论文 §III-B 明确保留最低 BG 的负数 11 补偿项；本模块缺少最低 BG 输入，当前逻辑对所有位组使用相同判定。详见 [论文与 RTL 差异](../PAPER_RTL_MAPPING.md)。

[返回模块索引](../README.md)
