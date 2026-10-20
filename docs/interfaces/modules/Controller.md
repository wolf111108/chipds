# Controller：端口与时序

源码：[`rtl/Controller.v`](../../../rtl/Controller.v#L22-L1251)；类别：`module`；分析基线：`eff876e`。

解析 36bit 串行配置，调度双缓冲 squeeze/compute、输入与符号 SRAM、权重预取和按 significance 的结果握手。

## 论文对应

论文 §II、图 2（PDF 第 2 页）的系统连接。串行初始化/握手端口属于本仓库实现细节，论文未给出逐端口协议。 论文 §III-A、图 3–4（PDF 第 3 页）：BSC 的 tile 装载、符号相关稀疏检测、前缀计数及有效地址压缩。

## 时钟、复位与接口约定

核心计算域 clk=clk_1G；上升沿采样、rst_n 低有效异步复位。波形采用边沿采样约定：I 为该沿之前的输入，O 为该沿之后的输出；内部 pre/post 标签同理。未画出的控制信号按图前提固定。

## 完整端口定义

位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。

| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |
| --- | --- | --- | --- | --- |
| `clk` | input | 标量 → 1 bit | unsigned | 本模块时钟，上升沿采样；顶层实际时钟域见本页接口约定。 |
| `rst_n` | input | 标量 → 1 bit | unsigned | 低有效复位；寄存器通常异步清零，具体例外见本页。 |
| `ena` | input | 标量 → 1 bit | unsigned | 总启动电平；Controller 经过两级同步，低电平使状态机返回 IDLE。 |
| `config_valid` | input | 标量 → 1 bit | unsigned | 串行配置请求电平；经三级移位的第 1/2 位形成上升沿脉冲，每个脉冲接收 1 bit。 |
| `config_value` | input | 标量 → 1 bit | unsigned | 串行配置数据；在 config_valid_shake_pulse 被时钟采样时移入 General_config[0]，36 bit 按高位先发。 |
| `EDN0` | input | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 分支 0 的有效地址个数，0..16；EDN_generator 在对应 compute_finish 沿锁存 16-Digit_sparsity。 |
| `EDN1` | input | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 分支 1 的有效地址个数，0..16；EDN_generator 在对应 compute_finish 沿锁存 16-Digit_sparsity。 |
| `weight_init_finish` | input | 标量 → 1 bit | unsigned | 到 feature_num-1 且 bank3 写请求生效时置 1；weight_load_st 为 0 时清零。 |
| `quantizer_hand_shake` | input | 标量 → 1 bit | unsigned | quantizer 已接收结果的握手；Controller 对其同步并检测上升沿，DAA 延迟一拍后清累加器。 |
| `input_SRAM_wr_en` | input | 标量 → 1 bit | unsigned | 顶层实际接 input_counter_update（单拍），用于输入初始化计数；与写控制器同名三拍写使能含义不同。 |
| `poping0` | output | 标量 → 1 bit | unsigned | 分支 0 的有效地址弹出使能；受 EDN、等待状态、significance 边界和末段冻结屏蔽。 |
| `poping1` | output | 标量 → 1 bit | unsigned | 分支 1 的有效地址弹出使能；受 EDN、等待状态、significance 边界和末段冻结屏蔽。 |
| `EDA_FIFO_loading0` | output | 标量 → 1 bit | unsigned | 分支 0 地址 FIFO 并行装载；对应 squeeze phase=0，分支 0 还受 first_round_bubble 门控。 |
| `EDA_FIFO_loading1` | output | 标量 → 1 bit | unsigned | 分支 1 地址 FIFO 并行装载；对应 squeeze phase=0，分支 0 还受 first_round_bubble 门控。 |
| `ITSB0_poping_finish` | output | 标量 → 1 bit | unsigned | 分支 0 处于 compute 且 poping0=0；清除 ITSB 输出 digit 和 sign。 |
| `ITSB1_poping_finish` | output | 标量 → 1 bit | unsigned | 分支 1 处于 compute 且 poping1=0；清除 ITSB 输出 digit 和 sign。 |
| `effective_addr` | output | ``[`EDD_LAYER*`t-1:0]`` → 64 bit | unsigned | 16 个 4 bit 初始子地址；低位槽为 0，依次至高位槽 15。 |
| `MSD_processing` | output | 标量 → 1 bit | unsigned | 最高 significance 的符号提取标志；RTL 额外排除最后两个 input segment，精确公式见 Controller。 |
| `ITSB0_compute_finish` | output | 标量 → 1 bit | unsigned | 分支 0 当前 compute 阶段完成；在相应上升沿允许 EDN 锁存已准备的下一组计数。 |
| `ITSB1_compute_finish` | output | 标量 → 1 bit | unsigned | 分支 1 当前 compute 阶段完成；在相应上升沿允许 EDN 锁存已准备的下一组计数。 |
| `last_seg_freeze` | output | 标量 → 1 bit | unsigned | 输入段计数达到 input_seg-1；结合正在计算的分支冻结另一缓冲/地址队列。 |
| `accumulation_finish` | output | 标量 → 1 bit | unsigned | 一个 significance 累加结束后置位并保持，等待 quantizer 握手；mode=2 有专门清除分支。 |
| `quantizer_hand_shake_pulse` | output | 标量 → 1 bit | unsigned | 握手同步上升沿，sync[1] & ~sync[2]；送 DAA 清累加器并释放 accumulation_finish。 |
| `last_digit` | output | 标量 → 1 bit | unsigned | 当前 significance 为最后一组的电平；与负激活 sign 相与触发最低 BG 的 +1 补偿。 |
| `compute_en` | output | 标量 → 1 bit | unsigned | 累加使能；Controller 为 (ITSB0_compute &#124; ITSB1_compute) & second_round_bubble；在 Digit_ACC 中使能旧 out 累加。 |
| `MS_Dw` | output | 标量 → 1 bit | unsigned | 最高权重 digit 标志；为 1 时 weight[3] 按负权解释，为 0 时 4 bit digit 按无符号解释。 |
| `input_SRAM_en` | output | 标量 → 1 bit | unsigned | ITSB0_SRAM_en &#124; ITSB1_SRAM_en，驱动输入 SRAM 读取。 |
| `ITSB0_load` | output | 标量 → 1 bit | unsigned | 分支 0 BG/符号装载脉冲；同时更新检测器的该分支稀疏统计。 |
| `ITSB1_load` | output | 标量 → 1 bit | unsigned | 分支 1 BG/符号装载脉冲；同时更新检测器的该分支稀疏统计。 |
| `input_token_addr` | output | ``[`INPUT_SRAM_ADDR-1:0]`` → 9 bit | unsigned | 处理阶段输入 SRAM 读地址；每次 ITS_accumulate_finish 递增，到 significance 数×input_seg 回卷。 |
| `EDA0_SRAM_wr_en` | output | 标量 → 1 bit | unsigned | 第 0 片 EDA SRAM 写使能：MSD_processing AND sign_wr_ext。 |
| `EDA0_SRAM_rd_en` | output | 标量 → 1 bit | unsigned | 第 0 片 EDA SRAM 读使能：非 MSD_processing 时随 input_SRAM_en。 |
| `EDA1_SRAM_wr_en` | output | 标量 → 1 bit | unsigned | 第 1 片 EDA SRAM 写使能：MSD_processing AND sign_wr_ext。 |
| `EDA1_SRAM_rd_en` | output | 标量 → 1 bit | unsigned | 第 1 片 EDA SRAM 读使能：非 MSD_processing 时随 input_SRAM_en。 |
| `EDA0_wr_addr` | output | ``[`EDA_SRAM_ADDR-1:0]`` → 9 bit | unsigned | 第 0 片 EDA SRAM 的 wr 地址；符号区域高 3bit 为 111，低 6bit 为 segment；其他路径用 EDA 子地址计数。 |
| `EDA0_rd_addr` | output | ``[`EDA_SRAM_ADDR-1:0]`` → 9 bit | unsigned | 第 0 片 EDA SRAM 的 rd 地址；符号区域高 3bit 为 111，低 6bit 为 segment；其他路径用 EDA 子地址计数。 |
| `EDA1_wr_addr` | output | ``[`EDA_SRAM_ADDR-1:0]`` → 9 bit | unsigned | 第 1 片 EDA SRAM 的 wr 地址；符号区域高 3bit 为 111，低 6bit 为 segment；其他路径用 EDA 子地址计数。 |
| `EDA1_rd_addr` | output | ``[`EDA_SRAM_ADDR-1:0]`` → 9 bit | unsigned | 第 1 片 EDA SRAM 的 rd 地址；符号区域高 3bit 为 111，低 6bit 为 segment；其他路径用 EDA 子地址计数。 |
| `input_seg` | output | ``[5:0]`` → 6 bit | unsigned | 输入维度的 16 元素段数，General_config[18:13]。 |
| `processing` | output | 标量 → 1 bit | unsigned | 状态为 SC/WC/CS/CW/SS 时为 1。 |
| `weight_load_st` | output | 标量 → 1 bit | unsigned | 状态为 WEIGHT_SRAM_INITIAL 或 SRAM_INITIAL 时为 1，控制权重初始化地址和完成标志。 |
| `weight_load0` | output | 标量 → 1 bit | unsigned | 分支 0 计算尾部的预取/装载脉冲；启动另一分支对应权重段，更新分支选择与 EDN_e。 |
| `weight_load1` | output | 标量 → 1 bit | unsigned | 分支 1 计算尾部的预取/装载脉冲；启动另一分支对应权重段，更新分支选择与 EDN_e。 |
| `Wait1_Exception` | output | 标量 → 1 bit | unsigned | EDN_e==4 且 weight_load0/1 有效时置位；延迟一拍后选择历史 digit/地址。 |
| `EDN1_Exception` | output | 标量 → 1 bit | unsigned | EDN_e==1 的电平，用于首项选择分支。 |
| `weight_loading_finish` | output | 标量 → 1 bit | unsigned | significance_finish 及延迟/结果握手等待的扩展指示；暂停权重读取及段切换。 |
| `EDN_e` | output | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 当前权重读序列有效项数；weight_load1 时锁存 EDN0，weight_load0 时锁存 EDN1。 |
| `second_round_bubble` | output | 标量 → 1 bit | unsigned | 复位为 0；经历两次准备轮完成后置 1，解除计算屏蔽；名字中的 bubble 为历史命名。 |
| `M0_LS1_shift_num` | output | ``[3:0]`` → 4 bit | unsigned | 配置移位字段 LS1；当前顶层有连线声明，但 quantizer 没有对应输入，尚未参与结果重建。 |
| `M0_LS2_shift_num` | output | ``[3:0]`` → 4 bit | unsigned | 配置移位字段 LS2；当前顶层有连线声明，但 quantizer 没有对应输入，尚未参与结果重建。 |
| `M0_LS3_shift_num` | output | ``[1:0]`` → 2 bit | unsigned | 配置移位字段 LS3；当前顶层有连线声明，但 quantizer 没有对应输入，尚未参与结果重建。 |
| `input_addr_counter` | output | ``[`INPUT_SRAM_ADDR-1:0]`` → 9 bit | unsigned | 初始化输入 SRAM 地址，Significance_counter * input_seg + Input_seg_counter。 |
| `SRAM_init` | output | 标量 → 1 bit | unsigned | 输入初始化阶段使能；weight_init_buffer 的同名端口在顶层连接 Weight_SRAM_init。 |
| `Weight_SRAM_init` | output | 标量 → 1 bit | unsigned | Controller 处于权重初始化状态时为 1。 |
| `input_SRAM_init_finish` | output | 标量 → 1 bit | unsigned | 输入最后一组 BG/最后一段写入后的完成标志；离开输入初始化状态后清零。 |
| `sram_init_finish` | output | 标量 → 1 bit | unsigned | 初始化完成；Controller 在 mode=1 时取输入完成，其余 mode 取输入完成 AND 权重完成。 |
| `feature_num` | output | ``[9:0]`` → 10 bit | unsigned | 输入维度总数，input_seg << 4，10 bit。 |
| `config_ack` | output | 标量 → 1 bit | unsigned | config_valid_sync[1] 的电平回显；它确认单次配置请求的同步状态。 |

## 时序图与逐拍说明

### Config CDC：单个配置 bit 的接收

ena 已同步为 1；config_valid 在 E0 前变高，config_value=B 在 E0 至 E2 保持。图中的 pulse 是同步寄存器更新后的组合值。

![Config CDC：单个配置 bit 的接收](../waves/Controller_1.svg)

[可编辑 WaveDrom 源文件](../waves/Controller_1.json)

E0：第一级采样请求。E1：sync[1]=1，因此 config_ack=1、pulse=1。E2：General_config 才按沿前 pulse 移入 B，同时 pulse 归零。每次请求应经历拉高/确认/拉低/确认的完整过程。初始第一个脉冲还使 IDLE→CONFIG；随后 35 个脉冲填完 36bit。

### Controller phase：EDN0=5 的计算阶段

当前状态 CS/CW，分支 0 compute；EDN0=5，second_round_bubble=1；无末段冻结和 significance_finish_ext。pre 行均为相应沿之前的组合控制。

![Controller phase：EDN0=5 的计算阶段](../waves/Controller_2.svg)

[可编辑 WaveDrom 源文件](../waves/Controller_2.json)

phase 0/1 没有输入读请求。phase 2=EDN-3 开始读下一 tile；phase 3=EDN-2 继续读并拉高 ITSB0_load/weight_load0；phase 4=EDN-1 发 compute_finish。完成沿后 phase 回 0，状态机按另一分支 squeeze_finish 决定切换或 SS。

### Controller sparse phase：EDN0=0..3

分支 0 compute，EDN0 固定在 0..3；无冻结或 significance 等待。

![Controller sparse phase：EDN0=0..3](../waves/Controller_3.svg)

[可编辑 WaveDrom 源文件](../waves/Controller_3.json)

计算 phase 仍走 0、1、2 三拍：phase0/1 读取，phase1 装载，phase2 完成。实际 pop 次数由 EDN 另行限制；EDN=0 不弹出。因此“阶段长 3 拍”与“有效乘法数 EDN”需分开计数。

## 边界条件与代码差异

**配置切片（以赋值为准）**

| 位段 | 字段 | 当前代码解释 |
| --- | --- | --- |
| [2:0] | significance | 编码 0..6 对应 2..8 个 2bit BG；7→0，为不适用配置 |
| [4:3] | weight_significance | 等于 0 时 MS_Dw=1 |
| [12:5] | ntokens | N_round 的终止配置；名称与“每轮 8 token”一起解释 |
| [18:13] | input_seg | 16 元素段数；feature_num=input_seg<<4 |
| [22:19] | output_seg | 已解析，后续主控制逻辑未使用 |
| [26:23], [30:27], [32:31] | LS1/LS2/LS3 shift | 输出移位配置，但未接入 quantizer |
| [34:33] | mode | 1 跳过权重初始化；2 令 processing_finish 恒为 0，并改变 accumulation_finish 清除 |
| [35] | first_weight_column_produce | 选择 EDA 子地址计数方向 |

**状态与调度**

| 状态 | 分支 0 / 分支 1 | 转移条件（按优先级） |
| --- | --- | --- |
| IDLE | 空闲 | config pulse→CONFIG |
| CONFIG | 串行配置 | counter=35：mode=1→SRAM_INITIAL，否则→WEIGHT_SRAM_INITIAL |
| WEIGHT_SRAM_INITIAL | 权重写入 | weight_init_finish→SRAM_INITIAL |
| SRAM_INITIAL | 输入写入 | sram_init_finish→SC |
| SC | squeeze / compute | finish→IDLE；s0完成且c1未完→WC；两者完成→CS；仅c1完成→SS |
| WC | wait / compute | finish→IDLE；s0与c1完成→CS |
| CS | compute / squeeze | finish→IDLE；s1完成且c0未完→CW；两者完成→SC；仅c0完成→SS |
| CW | compute / wait | finish→IDLE；s1与c0完成→SC |
| SS | squeeze / squeeze | finish→IDLE；两s完成→WC；仅s1完成→SC；仅s0完成→CS |

- ena_sync[1]=0 时无条件返回 IDLE。图中的 finish 指 processing_finish。
- 无冻结/握手停顿时，squeeze 为 3 拍，compute 为 max(3,EDN) 拍。pop 序列跨状态推进，不能只依据状态名重建 digit valid。
- `compute_en=(ITSB0_compute|ITSB1_compute)&second_round_bubble`。它没有逐项 AND EDN，因此零项/尾部气泡由 ITSB 输出清零等路径处理。
- `MSD_processing=(Significance_counter==0) & (Input_seg_counter!=input_seg-1) & (Input_seg_counter!=input_seg-2)`；`last_digit=(Significance_counter==input_significance_config-1)`。MSD/LSBG 行为不能仅从名称推断。
- `weight_load1` 锁存 EDN0 并选择权重分支 0；`weight_load0` 锁存 EDN1 并选择分支 1。
- 结果就绪在 significance_finish 后两拍置位并等握手；此时暂停跨 significance 推进。它不是整个矩阵唯一一次 done。
- 论文图 7–8 的 SSS pre-scan 与 dense/sparse 动态切换未在此状态机完整实现。

[返回模块索引](../README.md)
