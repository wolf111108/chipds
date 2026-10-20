# Weight_SRAM_controller：端口与时序

源码：[`rtl/Weight_SRAM_controller.v`](../../../rtl/Weight_SRAM_controller.v#L23-L430)；类别：`module`；分析基线：`eff876e`。

完成四组权重 SRAM 的跨域写请求、初始化地址、按有效子地址的读取和双分支历史选择。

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
| `processing` | input | 标量 → 1 bit | unsigned | 状态为 SC/WC/CS/CW/SS 时为 1。 |
| `poping0` | input | 标量 → 1 bit | unsigned | 分支 0 的有效地址弹出使能；受 EDN、等待状态、significance 边界和末段冻结屏蔽。 |
| `poping1` | input | 标量 → 1 bit | unsigned | 分支 1 的有效地址弹出使能；受 EDN、等待状态、significance 边界和末段冻结屏蔽。 |
| `weight_loading_finish` | input | 标量 → 1 bit | unsigned | significance_finish 及延迟/结果握手等待的扩展指示；暂停权重读取及段切换。 |
| `weight_load_st` | input | 标量 → 1 bit | unsigned | 状态为 WEIGHT_SRAM_INITIAL 或 SRAM_INITIAL 时为 1，控制权重初始化地址和完成标志。 |
| `effective_addr0` | input | ``[`EDD_LAYER-1:0]`` → 4 bit | unsigned | 分支 0 的 4bit 地址队头；poping0 时采样到 reg0，并把旧 reg0 保存为 reg1。 |
| `effective_addr1` | input | ``[`EDD_LAYER-1:0]`` → 4 bit | unsigned | 分支 1 的 4bit 地址队头；poping1 时采样到 reg0，并把旧 reg0 保存为 reg1。 |
| `Wait1_Exception` | input | 标量 → 1 bit | unsigned | EDN_e==4 且 weight_load0/1 有效时置位；延迟一拍后选择历史 digit/地址。 |
| `EDN1_Exception` | input | 标量 → 1 bit | unsigned | EDN_e==1 的电平，用于首项选择分支。 |
| `EDN_e` | input | ``[`EDD_LAYER+1-1:0]`` → 5 bit | unsigned | 当前权重读序列有效项数；weight_load1 时锁存 EDN0，weight_load0 时锁存 EDN1。 |
| `input_seg` | input | ``[5:0]`` → 6 bit | unsigned | 输入维度的 16 元素段数，General_config[18:13]。 |
| `second_round_bubble` | input | 标量 → 1 bit | unsigned | 复位为 0；经历两次准备轮完成后置 1，解除计算屏蔽；名字中的 bubble 为历史命名。 |
| `weight_load0` | input | 标量 → 1 bit | unsigned | 分支 0 计算尾部的预取/装载脉冲；启动另一分支对应权重段，更新分支选择与 EDN_e。 |
| `weight_load1` | input | 标量 → 1 bit | unsigned | 分支 1 计算尾部的预取/装载脉冲；启动另一分支对应权重段，更新分支选择与 EDN_e。 |
| `feature_num` | input | ``[9:0]`` → 10 bit | unsigned | 输入维度总数，input_seg << 4，10 bit。 |
| `weight_bank0_valid` | input | 标量 → 1 bit | unsigned | 第 0 组两片权重 SRAM 的 256bit 组包就绪脉冲，来自 200M 域。 |
| `weight_bank1_valid` | input | 标量 → 1 bit | unsigned | 第 1 组两片权重 SRAM 的 256bit 组包就绪脉冲，来自 200M 域。 |
| `weight_bank2_valid` | input | 标量 → 1 bit | unsigned | 第 2 组两片权重 SRAM 的 256bit 组包就绪脉冲，来自 200M 域。 |
| `weight_bank3_valid` | input | 标量 → 1 bit | unsigned | 第 3 组两片权重 SRAM 的 256bit 组包就绪脉冲，来自 200M 域。 |
| `weight_SRAM_wr_data` | input | ``[256-1:0]`` → 256 bit | unsigned | 256bit 权重组包；低 128bit/高 128bit 写一组两片 SRAM。 |
| `weight_branch_select` | output | 标量 → 1 bit | unsigned | weight_load1 时置 0；weight_load0 时置 1；选择权重地址分支，并接 Engine.ITS_load_select。 |
| `weight_bank0_wr_en` | output | 标量 → 1 bit | unsigned | 第 0 组权重 SRAM 写使能；同步 valid 上升沿展宽为 3 拍。 |
| `weight_bank1_wr_en` | output | 标量 → 1 bit | unsigned | 第 1 组权重 SRAM 写使能；同步 valid 上升沿展宽为 3 拍。 |
| `weight_bank2_wr_en` | output | 标量 → 1 bit | unsigned | 第 2 组权重 SRAM 写使能；同步 valid 上升沿展宽为 3 拍。 |
| `weight_bank3_wr_en` | output | 标量 → 1 bit | unsigned | 第 3 组权重 SRAM 写使能；同步 valid 上升沿展宽为 3 拍。 |
| `weight_SRAM_wr_data_sync` | output | ``[256-1:0]`` → 256 bit | unsigned | 任一 bank valid 同步上升沿时锁存的 256bit 权重写数据；其余周期保持。 |
| `Weight_wr_addr` | output | ``[9:0]`` → 10 bit | unsigned | 权重写地址；bank3 的写请求移位寄存器最低位为 1 时递增/末地址回卷。 |
| `weight_init_finish` | output | 标量 → 1 bit | unsigned | 到 feature_num-1 且 bank3 写请求生效时置 1；weight_load_st 为 0 时清零。 |
| `Weight_SRAM_rd_en` | output | 标量 → 1 bit | unsigned | 寄存权重读使能；processing 内由新段请求、有效个数和结束扩展信号控制。 |
| `Weight_addr` | output | ``[`WEIGHT_SRAM_ADDR-1:0]`` → 10 bit | unsigned | 10bit 权重读地址，{6bit segment,4bit 有效子地址}；首项/等待例外选择历史地址。 |

## 时序图与逐拍说明

### Weight read address：当前项与历史项

weight_branch_select=0、segment=2，Weight_load_Counter 非零；正常读使能另由控制器产生。

![Weight read address：当前项与历史项](../waves/Weight_SRAM_controller_1.svg)

[可编辑 WaveDrom 源文件](../waves/Weight_SRAM_controller_1.json)

E0 pop 地址 2 后，reg0=2，完整地址为 2*16+2=34。E1 pop 地址 5 后地址为 37，同时 reg1=2。E2 采样 Wait1_Exception 后延迟标志为 1，组合地址选择 reg1，回到 34。E3 恢复 reg0，地址为 37。

### Weight write：bank0 的同步写窗口

weight_load_st=1；图示 bank0 有一次 valid，其他 bank valid 为 0，宽数据保持。

![Weight write：bank0 的同步写窗口](../waves/Weight_SRAM_controller_2.svg)

[可编辑 WaveDrom 源文件](../waves/Weight_SRAM_controller_2.json)

E1 后同步 pulse=1；E2 锁存数据并将脉冲移入 wr_en_d1[0]。bank0_wr_en 展宽到 E2/E3/E4 后，共 3 拍。bank0 不推进 Weight_wr_addr；四组写完后由 bank3 的 wr_en_d1[0] 推进。

## 边界条件与代码差异

- Weight_addr 是组合输出（尽管声明为 reg），由寄存的 segment、reg0/reg1、选择位决定。没有额外输出地址寄存级。
- 地址选择优先级：Wait1_Exception_d1→reg1；否则 poping_d1→reg0；否则首项且 EDN1_Exception→reg0；否则首项→reg1；其余→reg0。
- 读使能优先级：!processing→0；finish 扩展→0；weight_load0/1→1；EDN_e=0→0；计数达到 EDN_e-1→0；其余→1。新段请求优先于 EDN=0。
- 初始化写使能没有被 weight_load_st 门控；该状态仅控制写地址/完成标志。上游须只在初始化时发 bank valid。
- bank3 写请求移位寄存器最低位触发地址推进，早于三拍写窗口结束；跨多个字地址的写入覆盖关系应结合真实 SRAM 波形核验。

[返回模块索引](../README.md)
