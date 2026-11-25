# 接口与数值合同

直连计算核为 `v2_gemm_core`。默认 P=2、C=16、K_MAX=64，分别表示并行 token 数、输出通道数和单 bank 的 K 深度。P 为大于等于 2 的偶数，C 和 K_MAX 为正整数。行、列、K 地址位宽分别为对应参数的 ⌈log₂⌉，最小 1 位。P8/C256/K768 使用相同接口。所有事件在 `clk` 上升沿采样；`rst` 为同步高有效复位，至少覆盖一个上升沿。

## 32 路位权累加与通道优先排出

在 `v2_gemm_core` 或 `v2_buffered_gemm` 设置 `ROW_DRAIN_LANES=32`。同一套接口支持 L≥2 路，默认参数 0 保留文末的单平面标量模式。每个 compute 仍扫描 16 个 K 位置上的一个 digit 平面，A8/W4 可跨四个 compute 驻留在同一个本地 bank。

设 `G = ceil(C/L)`。第 j 路从输出通道 `j*G` 起负责最多 G 个连续通道。排出时，各路同步选择本路的第 s 个通道（s 从 0 到 G−1），对应 tile 内列号 `c = j*G + s`。

| 上升沿事件 | 数据和状态 |
|---|---|
| `compute && cmd_ready` | 锁存 `digit_plane[1:0]` 和独立的 `weight_code[1:0]`。前者选择稀疏检测平面，后者取 0、1、2、3 时分别乘 1、4、16、64。PE 恢复每个乘积的符号并扩展位宽，再左移 `2*weight_code`、累加到本位置 ACC32。 |
| 同一输出 tile 的命令 | 首个 K 块的首个平面置 `first_tile=1`，其余平面及后续 K 块均置 0。重建 A8×W4 时依次发送 `(digit_plane,weight_code)=(0,0),(1,1),(2,2),(3,3)`。若只计算原始单平面部分和，可对所选平面配置 `weight_code=0`。 |
| 所有平面和 K 块完成后发 `drain` | 各列的配置指数为 `cfg_exp[c]=a+w[c]`。配置列 c 时，写入第 ⌊c/G⌋ 路的第 `c mod G` 项。各路选定一个通道后，将其指数锁存一次，供该通道的 P 个 token 共用。完整整数点积仅做一次 PoT 缩放与 binary32 舍入。硬件输出为加 bias 前的结果。 |
| PE 底行 → 反量化输入握手 | 在输入 valid 与 ready 同时为 1 的上升沿捕获 L 个底行 ACC。仅当前组的列向下移动一格，顶行装零，其他列保持。输入停顿时保留当前组与 token 位置。P 次接受后才选择下一组通道。 |
| `out_valid && out_ready` | `out_col=s` 是 lane 0 的列号。lane j 的 ACC32、FP32 分别位于 `out_acc_vec[32*j+:32]`、`out_fp32_vec[32*j+:32]`，写回坐标为 `(out_row, j*G + out_col)`。`out_lane_mask[j]` 在列号小于 C 时为 1，其余 lane 输出零并跳过写回。`out_acc/out_fp32` 给出 lane 0。 |
| 末组最后一个 token 被下游接收 | 此拍 `out_last=1`；随后产生 `drain_done`。反压时当前输出及标签保持稳定。在途预留空间用尽后，反压传至 PE 读口，所选列停止移位。所有 lane 共用一次向量握手。 |

P8/C256/L32 时，每路用一个 8 选 1 选择器连接底行的 8 个连续通道。首个向量携带 token 7 的通道 0、8、16、…、248，随后 7 个向量排出同一批通道的 token 6 至 0。第 9 个向量从 token 7 开始排出通道 1、9、17、…、249。lane 16 因此先处理通道 128 的全部 token，再处理 129，依次到 135。每个 tile 共传输 64 个向量。每个有效拍携带 1,024 bit FP32 和同宽的 ACC32 观测值，片外写回时间取决于下游接口。

C 与 L 无法整除时逐拍使用 `out_lane_mask`。例如 C=10、L=4 时 G=3。前三路依次负责 0–2、3–5、6–8，第四路仅有通道 9。s=0 时掩码为 `4'b1111`，s=1、2 时为 `4'b0111`。M/N 尾 tile 仍按实际张量范围裁剪。

排空命令接受沿即为首个向量预留 FIFO 槽位。下一上升沿，每个选中列的本地寄存器驱动该列的 P 个 ACC 移位，各反量化 lane 同拍采样移位前的底行。组首 token 在采样沿锁存 scale，同沿写入该列的新 scale 对本组生效。每次下游握手释放一个槽位。背压期间，已获预留的向量完成移位和采样，用尽信用后暂停预留。复位丢弃在途向量和输出，随后可发起新计算。

排出会移走所选列里的 ACC，完整排出后阵列为零；本地 SRAM 里的操作数可继续复用。需要在 K tile 间续加时，将 drain 放在归约末尾。归约按模 2³² 进行，数学结果作为有符号整数使用时须满足 INT32 范围。通道尺度在整个归约中保持一致。

## 共享缓冲顶层

`v2_buffered_gemm` 在核外增加共享 BRAM 与搬运器。默认 P8/C256/K768，`SHARED_WORDS=183552` 个 128 位字（2,868 KiB）。每个本地 bank 放 8×768 个 A8 和 768×256 个 W4。两个 bank 合计 204 KiB，三者总计 3,072 KiB。此预算计操作数有效容量，ACC、指数表、RAM 原语深宽对齐和布线由实现报告单列。共享空间由调用方分配，IA 与 W 均可使用任意地址范围。

| 信号 | 语义 |
|---|---|
| `wr_valid, wr_ready, wr_word_addr, wr_data[127:0]` | valid 和 ready 同为 1 时写一个完整字。地址以 16 字节为单位，有效范围为 0…SHARED_WORDS−1。调用方负责发起 DDR 读和相应的写握手。 |
| `load_valid, load_ready, load_act, load_weight, load_bank` | 一次握手锁定描述符。选中的操作数写入同一个本地 bank；允许仅更新其中一个，另一个在该 bank 内继续复用。 |
| `load_act_base, load_weight_base, load_k_last` | 两个独立的共享字基址，分别复制本地 K=0…load_k_last（含末行）。仅检查启用的操作数。 |
| `load_busy, load_done, load_error` | 握手后 busy 拉高并占用目标 bank。下一上升沿校验已锁存的描述符。非法命令在该沿同时发 done 和 error 并释放 bank；合法命令在最后一个本地写入完成后发 done。 |
| `compute, compute_bank, cmd_ready, drain` | 计算、续加、排出与下表直连核相同。搬运期间可计算另一 bank；计算期间可装载另一 bank。已接受的操作持有目标 bank。空闲时，同一沿争用同一 bank 的 compute 优先，load 继续保持 valid 等待 ready。排出期间两组操作数 bank 都可装载。 |

共享布局按 tile、K 行、行内字排序。每行 IA 占 `ceil(8*P/128)` 字，每行 W 占 `ceil(4*C/128)` 字；首字起始于低编号 lane，行尾未用的高位留空。M/N 尾块由调用方将无效 lane 填零。装载后仅对已完整初始化的本地行发 compute。计算接受时 `k_last` 为本地末行号，可小于装载的末行。复位中止在途操作，所有权释放；已部分覆盖的本地 tile 重新装载后再使用。

主机可在搬运期间填写其他共享地址。装载命令从握手沿起锁住选中操作数的源范围，覆盖校验拍，直到 done。校验期间同步复位会取消命令。空闲时最后一次主机写与描述符可同拍握手，已接受的写入会先于该描述符对同地址的物理读取生效。每个共享条带按 2,048 个字分页，最多四页组成一个页组。页组使能、读数据选择以及本地写口的整行和地址分级寄存。

主机写口宽度为 128 位。P8/C256 下，8 字对齐的权重基址支持每个读周期取出 256 个 W4；非对齐基址按行内的 8 个字拼接。一次双操作数装载先读 A，再读 W。有效描述符从接受沿到最后一个本地写入后 `load_done` 拉高共 **R+7 拍**，R 是实际片上读请求数。例如 768 行仅装载对齐 W 共 775 拍（R=768），装载 IA 和对齐 W 共 1,543 拍（R=1,536）。源范围在最后一次本地写入后释放。核内稀疏检测对本地 SRAM 按有效 K 取权重；片外搬运量由共享数据的复用方式决定。

### Expert gate_proj 的地址示例

对于 50×720 的 A8 输入和 720×2048 的 W4 矩阵，可从共享字地址 0 起依次存 8 个输出通道 tile，每个 tile 为 720 行 × 8 字；第 n 个权重基址为 `n*5760`。IA 从字地址 46080 起存 7 个 token tile，第 m 个 IA 基址为 `46080+m*720`。每个 K 行最低 8 字节放激活，最后一个 token tile 有两个有效 token。该共享布局实际占 720 KiB 权重和 78.75 KiB IA（含行对齐及尾 token）。

固定一个通道 tile 时，先发 A+W 装载，`load_k_last=719`，完成后选择该 bank 做 compute。换下一组 token 时向同一 bank 发仅 A 装载，保留该组的权重；每个新输出块均取 `first_tile=1`，并在复用 ACC 前完成 drain。也可先将同一 W tile 装入两个 bank，再在它们之间交替装载 IA 和计算。多个 digit 平面可复用已装载的同一对操作数。

## 直连计算核公共信号与标量模式

| 方向 | 信号 | 上升沿语义 |
|---|---|---|
| 入 | `act_we, act_bank, act_addr, act_data[P*8]` | 写入一个 K 地址的 P 个补码 INT8，token 0 位于最低字节。 |
| 入 | `weight_we, weight_bank, weight_addr, weight_data[C*4]` | 写入一个 K 地址的 C 个补码 INT4，通道 0 位于最低半字节。两个 SRAM 写口可独立选址、使能，也可同拍写。 |
| 入 | `cfg_we, cfg_col, cfg_exp[6:0]` | 配置一个输出通道的合并反量化指数，7 位有符号数，范围 −64…63。可与装载或计算重叠；排出前配置完成，并保持表内容到 drain_done。 |
| 入 | `compute, compute_bank, first_tile, k_last, digit_plane[1:0], skip_enable` | cmd_ready 为 1 时给一个 compute 脉冲，其余字段在该沿锁定。digit_plane 选择 0…3 中的一个二位平面（0 为最低位）。按每窗口 16 个 K 处理 0…k_last。first_tile 为 1 时先清 ACC，为 0 时续加同一平面的下一 K tile。skip_enable=1 时仅发射有效 K。 |
| 入 | `drain` | 最后一个 K 块完成后，cmd_ready 为 1 时给一个排出脉冲。外围保证 compute 与 drain 互斥。 |
| 出 | `cmd_ready, compute_done, drain_done` | 空闲时可接受一个命令。compute_done 是该块所有 ACC 已更新的单拍事件；drain_done 在末个输出握手后拉高一拍。完成脉冲被采样的同一沿可接收下一命令。 |
| 出 | `issue_valid` | 每个高电平采样沿对应 PE 接受一个共享 BG，可直接在测试台计数。 |
| 出/入 | `out_valid, out_ready` | 两者均为 1 的上升沿传输一个结果。反压期间保持有效位和当前负载。 |
| 出 | `out_row, out_col, out_acc[31:0], out_fp32[31:0], out_last` | 行优先，从 (0,0) 至 (P−1,C−1)。out_acc 为补码 ACC32 观测值；out_fp32 为反量化的 IEEE 754 binary32 位模式。末元素的 out_last=1。 |

## 标量模式外围调用示例

以两个 K tile 合成同一平面的一块部分和为例。

1. 写 bank 0 的 A、W，配置各列的指数。
2. 在 cmd_ready 有效时发 compute，选择 bank 0、digit_plane=g、first_tile=1。计算期间向 bank 1 写第二块。
3. 第二块写完且首块 compute_done 后，再发 compute，选择 bank 1、同一 digit_plane=g、first_tile=0。此时可以复用 bank 0。
4. 末块 compute_done 后发 drain。外围用 out_ready 接收 P×C 个结果。切换平面或输出块时重新置 first_tile=1。

每个 bank 的写口按使能无条件写入。外围只向自己持有的 bank 写数据，计算 bank 在 compute_done 时释放。排出只读 ACC，两个操作数 bank 都可装载。外围负责短 M/N 边界的零填充和输出裁剪；短 K 直接设置 k_last。复位期间撤销写使能和命令，丢弃未完成的输出块；重新配置所需数据后以 first_tile=1 开始。

## 标量模式计算与排出

每次 compute 指定一个平面 g。令 d_g(A) 为该平面含符号的 digit 系数，使 A = Σ_g 4^g d_g(A)。正数直接取对应二位；对负数先取反、仅为最低平面加一，再施加负号。例如 −4 的最低平面系数为 −4。稀疏检测使用补偿后的系数。

对于一个输出坐标 (t,c)，`out_acc = S_g = Σ_k d_g(A[t,k]) × W[k,c]`，覆盖自 first_tile 起同一平面的全部 K tile。部分和使用模 2³² 的 ACC32；以有符号整数解释时，调用方须保证所需结果落入 INT32。跨平面的乘位权与求和由调用方处理。

`out_fp32 = RNE_binary32(S_g × 2^cfg_exp[c])`。对称 PoT 量化时，假设 A 的尺度为 2^a、W 第 c 列的尺度为 2^w，且两个尺度在本次 K 归约范围内固定：

| 输出用途 | 写入 cfg_exp[c] | FP32 的含义 |
|---|---:|---|
| 查看未计入位权的平面结果 | a+w | 对 S_g 施加 A、W 量化尺度 |
| 在核外直接加各平面的浮点贡献 | a+w+2g | 已计入 4^g 的实数贡献 |

两种用法中 `out_acc` 都是 S_g。cfg_exp 为 7 位有符号数，合并后的指数必须在 −64…63 内。举例，A=6、W=3、尺度乘积为 1/8 时，g=0 与 g=1 的原始部分和为 6 和 3。指数分别配置为 −3 和 −1，两个输出为 0.75 和 1.5，合计 2.25。需要与完整整数点积后一次反量化逐位相同时，可在核外用足够位宽重建 Σ_g 4^g S_g，再统一舍入；各平面独立转换或外部浮点相加都存在舍入边界。

## 时序与存储边界

外部每次写入一个 K 的完整 A8 行。激活 SRAM 按 k mod 16 分为最多 16 路，各路保存连续窗口中的相同位置；计算时并行读出一个窗口。P=8 时完整窗口的片内读出为 16×64=1,024 位原始数据，检测其中选定平面的 256 个数位比特，并使用 A8 符号做补偿。W SRAM 每个地址保存 C 个 W4。每个有效 K lane 依次触发一次目标地址的权重读和一次 PE 发射。全零窗口在稀疏模式占一个扫描槽，W 读使能为零；最后窗口先屏蔽超出 k_last 的位置。dense 模式发射所有合法 K，包含 digit 全零的行。

当前窗口发射的同时可预读下一窗口。两个 tile bank 的选择独立于窗口位置。复位清除在途有效位，first_tile 产生的清零命令由各 PE 簇局部分发。

PE 在第 1 个上升沿接受一组，在第 6 个上升沿提交到局部累加器，可连续每拍接收。标量模式的读出第一级在每行每 32 列中选择并寄存一个 ACC，第二级在这些局部结果中选择。排出电路按发出的读请求预留 FIFO 空间，容纳两级 ACC 读取及四级反量化的在途结果。无背压时启动后每拍输出一个元素。

工程只有一个时钟域；OOC 目标 5 ns、clock uncertainty 0.2 ns，端口 max/min delay 为 1/0 ns。cmd_ready 为状态及复位的组合解码，out_valid 与输出负载来自小 FIFO 的指针和读口。OOC 脚本单列输入、内部和输出路径的 STA。文件清单位于 `v2/rtl/files.f`，路径相对仓库根目录。可移植仿真定义 `BG_PE_BEHAVIORAL`；综合使用真实 DSP48E1。

### Resident operand profile (VC709 row32)

With RESIDENT_TILES=1 the core has eight IA slots and 32 weight slots. At P8/C256/K768 these hold 48 KiB and 3 MiB respectively. act_bank[2:0] and weight_bank[4:0] select independent write slots. compute_bank[7:0] is {weight_slot[4:0], act_slot[2:0]}, sampled on compute acceptance. Keep both source slots intact until compute_done. Writes to other slots can overlap compute. Software can preload all eight W blocks and seven IA blocks for a 50×720 by 720×2048 step and select 56 pairs with no operand reloading. Overwrite slots when the source tensor changes. Existing two-bank configurations use RESIDENT_TILES=0 and their original one-bit port contract.

Run the registered resident-core 5 ns implementation with
`bash v2/scripts/run_route.sh --resident-registered`. This profile uses direct operand ports and the row32 ACC column placement. Check the fresh run's stage.txt, routed_hierarchy.rpt and summary.csv for actual BRAM mapping and timing. Existing Phase P replay commands still select the baseline two-bank profile.

To exercise the independent read selection:
```sh
iverilog -g2012 -s tb_resident_slots -o /tmp/resident_slots.vvp v2/rtl/mm_tile_ram.sv v2/rtl/mm_tile_frontend.sv v2/sim/quick/tb_resident_slots.sv
vvp /tmp/resident_slots.vvp
```

### Plane-at-a-time soft ACC16 and ping/pong operand buffers

Select the complete new profile with `bash v2/scripts/run_route.sh --soft16-plane`
(VC709, 5 ns, P8/C256/K768/L32). The script sets V2_SOFT16_PLANE for synthesis,
uses the registered direct-core fixture with RESIDENT_TILES=2, and skips the
old ACC-DSP placement constraints. Check stage.txt, summary.csv, routed_util.rpt
and routed_hierarchy.rpt for measured timing and resources. The expected 340
DSP48E1s implement the packed multiplies.

| Store | Total | Per half | Write address within half |
|---|---:|---:|---|
| IA | 256 KiB | 128 KiB | 14-bit row, 8 A8 per row |
| W | 1 MiB | 512 KiB | 12-bit row, 256 W4 per row |

act_bank and weight_bank select the write half independently. compute_bank
is {half[0], W_base_row[11:0], IA_base_window[9:0]}. IA starts on a 16-row
boundary. For K rows require 16*IA_base_window+K <= 16384 and W_base_row+K
<= 4096. Limits apply per half. The driver owns allocation, swaps halves
after use, and writes the inactive half while the other is computing.
Both operands for a compute use the same half. A 720 KiB matrix spans batches.

Issue one compute with digit_plane=g and 1 <= K=k_last+1 <= 768. Each compute
clears the 16-bit signed fabric accumulator. The command interface requires a
drain before the next compute. first_tile and weight_code have no arithmetic
effect in this profile. The output is the unshifted signed plane sum,
sign-extended to ACC32; FP32 is this partial times the programmed power-of-two
scale. Reconstruct the integer dot product outside the core by summing
partial[g] * 4^g over four planes and all K tiles before final dequantization.
For K=768 the absolute unshifted bound is 24,576.

Regression commands (NumPy required):

```bash
python3 v2/sim/soft16/run.py --sim vcs
python3 v2/sim/soft16/run.py --sim vcs --replay build/bg50
```

The directed case fills and reuses alternating halves, checks dense/skip issue
counts, compares every partial ACC and FP32 beat under output stalls, and
checks weighted recombination against A8×W4. The optional replay takes verified
Phase P operands. Four drains per tile change timing; previous single-drain
benchmark results apply only to the previous core. Icarus is also supported.
