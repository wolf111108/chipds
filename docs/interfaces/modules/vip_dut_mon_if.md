# vip_dut_mon_if：端口与时序

源码：[`sim/ben/vip/dut_vip/vip_dut_if.sv`](../../../sim/ben/vip/dut_vip/vip_dut_if.sv#L94-L173)；类别：`interface`；分析基线：`eff876e`。

UVM 只读内部探针接口，监视 BSC token0、两路地址压缩和 Controller 计数器。

## 论文对应

属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。

## 时钟、复位与接口约定

clk 接 clk_1G；pck @(posedge clk)，input #1step。因此读到寄存器更新前的状态。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | 测试平台 clk_1G；pck 在上升沿前 #1step 采样内部监视信号。 |
| `ITSB0_p0_ITSB_load` | input | 标量 → 1 bit | unsigned | 监视 token0/分支0 的 ITSB_load。 |
| `ITSB0_p0_ITS_from_SRAM` | input | ``[31:0]`` → 32 bit | unsigned | 监视 token0/分支0 的 16×2bit 输入 tile。 |
| `ITSB1_p0_ITSB_load` | input | 标量 → 1 bit | unsigned | 监视 token0/分支1 的 ITSB_load。 |
| `ITSB1_p0_ITS_from_SRAM` | input | ``[31:0]`` → 32 bit | unsigned | 监视 token0/分支1 的 16×2bit 输入 tile。 |
| `ITSB0_compute_finish` | input | 标量 → 1 bit | unsigned | 分支 0 当前 compute 阶段完成；在相应上升沿允许 EDN 锁存已准备的下一组计数。 |
| `ITSB1_compute_finish` | input | 标量 → 1 bit | unsigned | 分支 1 当前 compute 阶段完成；在相应上升沿允许 EDN 锁存已准备的下一组计数。 |
| `EDA_FIFO_loading0` | input | 标量 → 1 bit | unsigned | 分支 0 地址 FIFO 并行装载；对应 squeeze phase=0，分支 0 还受 first_round_bubble 门控。 |
| `EDA_FIFO_loading1` | input | 标量 → 1 bit | unsigned | 分支 1 地址 FIFO 并行装载；对应 squeeze phase=0，分支 0 还受 first_round_bubble 门控。 |
| `D_reg` | input | ``[15:0]`` → 16 bit | unsigned | 监视信号：16bit 跨 token 稀疏掩码，1 表示所有 8 token 的该位置均可按当前逻辑跳过。 |
| `Zero_counter_0` | input | ``[4*15-1:0]`` → 60 bit | unsigned | 分支 0 的 15×4bit 稀疏前缀计数；对应 load 沿更新，其余时间保持。 |
| `Zero_counter_1` | input | ``[4*15-1:0]`` → 60 bit | unsigned | 分支 1 的 15×4bit 稀疏前缀计数；对应 load 沿更新，其余时间保持。 |
| `EDN0` | input | ``[4:0]`` → 5 bit | unsigned | 分支 0 的有效地址个数，0..16；EDN_generator 在对应 compute_finish 沿锁存 16-Digit_sparsity。 |
| `EDN1` | input | ``[4:0]`` → 5 bit | unsigned | 分支 1 的有效地址个数，0..16；EDN_generator 在对应 compute_finish 沿锁存 16-Digit_sparsity。 |
| `AR0_effective_addr_layer1` | input | ``[4*16-1:0]`` → 64 bit | unsigned | 监视 Address_Router0 第 1 层组合输出，16×4bit；四层均无中间寄存器。 |
| `AR0_effective_addr_layer2` | input | ``[4*16-1:0]`` → 64 bit | unsigned | 监视 Address_Router0 第 2 层组合输出，16×4bit；四层均无中间寄存器。 |
| `AR0_effective_addr_layer3` | input | ``[4*16-1:0]`` → 64 bit | unsigned | 监视 Address_Router0 第 3 层组合输出，16×4bit；四层均无中间寄存器。 |
| `AR0_effective_addr_layer4` | input | ``[4*16-1:0]`` → 64 bit | unsigned | 监视 Address_Router0 第 4 层组合输出，16×4bit；四层均无中间寄存器。 |
| `AR1_effective_addr_layer1` | input | ``[4*16-1:0]`` → 64 bit | unsigned | 监视 Address_Router1 第 1 层组合输出，16×4bit；四层均无中间寄存器。 |
| `AR1_effective_addr_layer2` | input | ``[4*16-1:0]`` → 64 bit | unsigned | 监视 Address_Router1 第 2 层组合输出，16×4bit；四层均无中间寄存器。 |
| `AR1_effective_addr_layer3` | input | ``[4*16-1:0]`` → 64 bit | unsigned | 监视 Address_Router1 第 3 层组合输出，16×4bit；四层均无中间寄存器。 |
| `AR1_effective_addr_layer4` | input | ``[4*16-1:0]`` → 64 bit | unsigned | 监视 Address_Router1 第 4 层组合输出，16×4bit；四层均无中间寄存器。 |
| `Significance_counter` | input | ``[2:0]`` → 3 bit | unsigned | 监视信号：从最高 BG 开始的 significance 序号，3bit。 |
| `Input_seg_counter` | input | ``[5:0]`` → 6 bit | unsigned | 监视信号：当前 16 元素输入段序号，6bit。 |
| `input_token_addr` | input | ``[8:0]`` → 9 bit | unsigned | 处理阶段输入 SRAM 读地址；每次 ITS_accumulate_finish 递增，到 significance 数×input_seg 回卷。 |

## 时序图与逐拍说明

### Monitor interface：沿前与沿后区分

E0 前 EDN0=0，E0 compute_finish0=1 且 sparsity0=11；之后无更新。

![Monitor interface：沿前与沿后区分](../waves/vip_dut_mon_if.svg)

[可编辑 WaveDrom 源文件](../waves/vip_dut_mon_if.json)

E0 的 pck 样本仍为旧 EDN0=0；DUT 在同沿 NBA 后更新为 5。E1 的 pck 才采到 5。分析 monitor 日志时需明确这个采样偏移。

## 边界条件与代码差异

所有端口均为 input；AR*_effective_addr_layer* 是组合探针，Zero_counter_*/EDN* 是寄存状态。接口默认 BNUM=128 与当前 DUT b=256 不一致，但这些探针位宽按实际显式声明列出。

[返回模块索引](../README.md)
