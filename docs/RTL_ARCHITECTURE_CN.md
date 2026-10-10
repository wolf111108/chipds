# RTL 系统架构与设计细节

本文按 `main` 分支的 [`rtl/`](../rtl/) 源码分析，关联 [C 参考模型说明](C_MODEL_CN.md)。它描述的是一个采用数字稀疏跳过的数据流矩阵乘法加速器 RTL，输入被预处理为数字和符号后存入 SRAM，按有效地址读出权重，在 PE 阵列中累加。以下“设计意图”和“源码可观察行为”严格区分；本文没有宣称完成仿真、综合或形式等价验证。

## 1. 顶层边界与规模

[`Accelerator_top`](../rtl/Accelerator_top.v#L22-L37) 接收 `clk_1G`、`clk_200M` 及各自复位，`ena`、串行 `config_valid/config_value`、加载使能及两路 16 位初始化数据；输出 `config_ack`、`quantization_out` 和 14 位 `Q_out`。名称中的 1G/200M 表示端口预期时钟，不等于已验证的收敛频率。

[`config1.v`](../rtl/config1.v) 固定了 `d=2` 位输入数字、`p=8` 路 token、`t=16` 个段内位置、`s=768` 输入维、`b=256` 输出列、`WEIGHT_D=4`、`PE_OUT=14`、`PE_BANK=16`。顶层显式例化 16 个 `DAA`，每个 DAA 生成 8×16 个 `Digit_ACC`，合计 2048 个数字累加单元；宏名 `NPE=1024` 与这个**按 RTL 例化数计算**的总数不同，不宜直接引用宏作为实例统计。16 个 DAA 各负责 16 个输出列，合成 256 列；每列对应 8 路 token 的累加输出，即 `8×256×14` 位宽的输出阵列。

```mermaid
flowchart TD
  A["串行配置与 16 位加载"] --> B["Controller 和初始化缓冲"]
  B --> C["输入/EDA/权重 SRAM"]
  C --> D["稀疏检测与双路 ITSB"]
  D --> E["地址路由及权重选取"]
  E --> F["16 个 DAA / 2048 个 Digit_ACC"]
  F --> G["quantizer 锁存、串行输出"]
```

## 2. 存储层及两时钟域

顶层使用两片 `512×128` input SRAM，组成每地址 256 位输入数字；两片 `512×64` EDA SRAM；八片 `1024×128` weight SRAM，组成每读地址 1024 位，即 256×4 位权重行。[`sram_combo_*`](../rtl/sram_combo_1024x128.v) 将读写使能和地址映射到具体 SRAM 宏，单端口读写冲突时优先选择写地址。EDA 存储器中还保存后续位所需的符号信息，地址生成在 `Controller`。

`input_init_buffer` 和 `weight_init_buffer` 在 200M 域把 16 次 16 位传输组为 256 位；输入写控制器和权重控制器在 1G 域同步有效信号并驱动 SRAM。权重缓冲每组 256 位轮换四组 bank valid，以匹配八片 128 位 SRAM 的四组配对。`rst_sync` 为计算域复位产生内部同步释放复位；顶层量化输出端仍使用 200M 域复位。

**跨时钟边界注意：** 源码对若干 valid/握手做多级同步，但 256 位总线采用“有效信号同步后采样总线”的方式，且 `accumulation_finish` / 宽输出阵列通向 200M `quantizer`。是否满足总线保持、相位和亚稳态要求，需结合外部加载协议和 CDC 检查，不能仅凭两级 valid 寄存器认定全系统 CDC 已验证。

## 3. 稀疏检测、地址压缩与双通道

[`Digit_Sparsity_Exploiting_Engine`](../rtl/Digit_Sparsity_Exploiting_Engine.v) 连接一个 `digit_sparsity_detector`、两个 `Address_Router`、一个 `EDN_generator`、每路 token 各两份 `ITSB` 和一个 `ED_mux`。输入 SRAM 每次供给 8×16 个 2 位数字；符号位从对应缓存路径获得。检测器对同一位置跨 8 路求共同零条件，形成 `D_reg`，用前缀计数构成 `Zero_counter`，并输出本段稀疏数。[`Address_Router`](../rtl/Address_Router.v) 的四层选择网络根据计数的二进制位向前路由原始位置 0..15，将有效地址写进 FIFO；`poping` 时逐个输出地址，`freezing` 时保持。`EDN_generator` 将零数转换成有效数字数 `EDN0/EDN1`。

两套地址 FIFO 和 ITSB 缓冲可交替承担“准备下一段有效数字”和“弹出当前段有效数字”。每个 `ITSB` 按 4 位 EDA 在 16 个两位数字和符号中选取一个；每个 `ED_mux` 从通道 0/1 选一路，处理负数数字取反，随后把同一数字和符号复制到 16 个 DAA 列组。准备与计算的交替由控制器驱动，实际时序还包含 `freezing`、`first_load`、`Wait1_Exception` 与 `EDN1_Exception` 等边界逻辑。因此有效地址数减少的是**每段、每输入位的访问/计算轮数**，不是物理 PE 数量。

[`digit_sparsity_detector.v`](../rtl/digit_sparsity_detector.v) 和 C 模型的检测条件应在最高位、负数及最低位分别比对；C 最低位不压缩，硬件的地址旁路及控制条件也应单独验证。地址 0 有效、全零段、有效个数 1/4/16 都是关键边界。

## 4. 控制器：配置、状态与地址

[`Controller.v`](../rtl/Controller.v#L107-L148) 有 `IDLE`、`CONFIG`、`WEIGHT_SRAM_INITIAL`、`SRAM_INITIAL`、`SC`、`WC`、`CS`、`CW`、`SS` 九种状态。`SC/CS` 对应两通道交替承担 squeeze/compute，`WC/CW` 为一方等待，`SS` 为双路 squeeze；状态转移依据 squeeze finish、compute finish 与 processing finish。[状态转移](../rtl/Controller.v#L247-L390) 反映有效数字数量变化造成的非固定计算时长。控制器还维护输入段、输入数字位、token 轮次、弹出计数、权重读地址和输出握手。

36 位串行配置的**实际切片**如下，应以赋值语句而非其上方旧注释为准：

| 位段 | 字段 | 作用 |
| --- | --- | --- |
| [2:0] | `significance` | 输入数字位数相关配置 |
| [4:3] | `weight_significance` | 权重数字配置；为 0 时 `MS_Dw=1` |
| [12:5] | `ntokens` | token 轮次 |
| [18:13] | `input_seg` | 16 元素段数，`feature_num=input_seg<<4` |
| [22:19] | `output_seg` | 输出段数 |
| [26:23], [30:27], [32:31] | `M0_LS1/LS2/LS3_shift_num` | 多轮位移配置输出 |
| [34:33] | `mode` | 初始化/处理路径选择 |
| [35] | `first_weight_column_produce` | 权重列相关控制 |

注：源码注释把 [34:31] 标为移位字段，与真实切片重叠；表格按真实赋值列出。当前 `CONFIG` 结束后通常依次初始化权重和输入；`mode==1` 可跳过权重初始化，`mode==2` 的 `processing_finish` 另有特殊处理。不能据此推广所有 mode 的完整软件协议。

## 5. 权重寻址与数字累加

[`Weight_SRAM_controller.v`](../rtl/Weight_SRAM_controller.v) 将当前通道弹出的有效地址同输入段地址组合，生成 `Weight_addr`；跟踪 `EDN_e`、weight load 计数，并根据双路 `poping`、等待例外和首拍条件选择权重地址。八片宏同地址读取后，1024 位 `weight_row` 切成 16 组×16 个 4 位权重，逐组送入 DAA。写入时四组 bank valid 分别控制每组两片 SRAM。

[`DAA.v`](../rtl/DAA.v) 内，每个 4 位权重在 8 个 token 行共享；每行接一个 2 位数字和符号，产生 14 位累加输出。[`Digit_ACC.v`](../rtl/Digit_ACC.v) 手工展开部分积、半加器及符号位处理，寄存 7 位单步结果，再在 `compute_en` 时加到 `acc_out`；`quantizer_hand_shake` 清除累加寄存器。它通过 `MS_Dw` 解释最高权重数字的符号位，通过 `last_digit & signbit` 处理输入末位修正。软件中显式的 `4^q` 与 `16^Dw` 位权重建，不能简单从这个模块的一次加法推断已经在 PE 内完成；需结合控制器配置和完整多轮数据组织核验。

[`quantizer.v`](../rtl/quantizer.v) 在握手时锁存 2048 个 14 位 PE 结果，随后用 10 位计数器对其中 1024 个槽位逐拍移位并输出 `Q_out`。**这里值得特别核查：** 输入总线宽度为 `p*PE_OUT*b=8*14*256`，移位寄存器同宽，然而结束条件是计数 1023（1024 次）。源码未执行缩放、舍入、饱和或偏置加法。为何只输出一半槽位，以及多轮读出是否覆盖另一半，须依据 UVM 波形/配置协议确认；不能把当前 `Q_out` 直接称作完整 8×256 的量化矩阵。

## 6. C 与 RTL 对比和验证路线

| 维度 | C 参考模型 | RTL |
| --- | --- | --- |
| 数据表示 | 整型数组 `X[8][768]`、`W[768][256]` | 2 位数字、符号缓存、4 位权重数字和 14 位 PE |
| 稀疏性 | 跨 8 路共同零检测、软件循环跳过 | 检测器＋地址 FIFO 控制硬件访问轮数 |
| 地址调度 | 48 段×6 输入位，按程序顺序迭代 | 双 ITSB ping-pong、可变 EDN 和等待状态 |
| 输出 | 全部 8×256 个整数积逐项比较 | 阵列累加后 14 位串行 `Q_out`；代码仅输出 1024 拍 |
| 位权/权重轮 | C 显式乘 `4^q` 和 `16^Dw` | 依赖输入编排及配置，源码不能单独证明最终重建 |
| 偏置与量化 | 偏置读入但未参与默认结果 | 当前输出模块无偏置或算术量化逻辑 |

建议从一个 16 元素段开始建立可复核的检查点：① 输入 8×16 个数字与符号；② 检测的 16 位零掩码、EDN 和地址序列；③ 每一地址的 8 路数字、符号及 256 个权重数字；④ PE 的 7 位单步结果及 14 位累加；⑤ 跨输入位和权重数字的结果重建；⑥ 1024 拍串行顺序与下一批输出。这一顺序能定位算法值错误和握手错拍。已有 [`sim/`](../sim/) 提供 UVM 测试平台，但运行依赖外部仿真器/库，文档结论是静态源码分析。

## 7. 源码目录速查

| 文件 | 职责 |
| --- | --- |
| `Accelerator_top.v` | 顶层连接、SRAM 与阵列实例 |
| `Controller.v` | 配置解析、状态机、段/轮计数、双缓冲调度 |
| `Digit_Sparsity_Exploiting_Engine.v` | 检测、路由、双 ITSB、数字分发 |
| `digit_sparsity_detector.v`, `Address_Router.v`, `EDA_generator.v` | 零检测/计数、四层有效地址、有效个数；后者文件内模块名为 `EDN_generator` |
| `ITSB.v`, `EAD_mux.v` | 地址选数、符号与双通道选择；后者文件内模块名为 `ED_mux` |
| `Weight_SRAM_controller.v` | 权重写入、读地址和双通道调度 |
| `DAA.v`, `Digit_ACC.v`, `DAA_ha.v` | 阵列、单元乘加及半加器 |
| `input_init_buffer.v`, `weight_init_buffer.v`, `Input_SRAM_wr_controller.v` | 200M 组包与 1G 写入控制 |
| `sram_combo_*.v`, `ts1n28*.v` | SRAM 封装和工艺宏仿真模型 |
| `quantizer.v`, `rst_sync.v`, `config1.v`, `filelist.f` | 输出移位、复位、宏配置及旧环境绝对路径文件表 |

`filelist.f` 使用原开发机绝对路径；复现时须更新。关于外部标准单元模型与工具路径限制，见根目录 [README](../README.md)。
