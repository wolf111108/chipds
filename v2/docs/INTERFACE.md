# 接口与数值合同

顶层为 `v2_gemm_core`。默认 P=2、C=16、K_MAX=64，分别表示并行 token 数、输出通道数和单 bank 的 K 深度。P 为大于等于 2 的偶数，C 和 K_MAX 为正整数。行、列、K 地址位宽分别为对应参数的 ⌈log₂⌉，最小 1 位。P8/C256/K768 使用相同接口。所有事件在 `clk` 上升沿采样；`rst` 为同步高有效复位，至少覆盖一个上升沿。

| 方向 | 信号 | 上升沿语义 |
|---|---|---|
| 入 | `act_we, act_bank, act_addr, act_data[P*8]` | 写入一个 K 地址的 P 个补码 INT8，token 0 位于最低字节。 |
| 入 | `weight_we, weight_bank, weight_addr, weight_data[C*4]` | 写入一个 K 地址的 C 个补码 INT4，通道 0 位于最低半字节。两个 SRAM 写口可独立选址、使能，也可同拍写。 |
| 入 | `cfg_we, cfg_col, cfg_exp[6:0]` | 配置一个输出通道的合并反量化指数，7 位有符号数，范围 −64…63。可与装载或计算重叠；排出前配置完成，并保持表内容到 drain_done。 |
| 入 | `compute, compute_bank, first_tile, k_last, skip_enable` | cmd_ready 为 1 时给一个 compute 脉冲，其余字段在该沿锁定。处理指定 bank 的 0…k_last，共 k_last+1 行。first_tile 为 1 时先清 ACC，为 0 时续加。skip_enable 控制本次是否跳过共享全零 BG。 |
| 入 | `drain` | 最后一个 K 块完成后，cmd_ready 为 1 时给一个排出脉冲。外围保证 compute 与 drain 互斥。 |
| 出 | `cmd_ready, compute_done, drain_done` | 空闲时可接受一个命令。compute_done 是该块所有 ACC 已更新的单拍事件；drain_done 在末个输出握手后拉高一拍。完成脉冲被采样的同一沿可接收下一命令。 |
| 出 | `issue_valid` | 每个高电平采样沿对应 PE 接受一个共享 BG，可直接在测试台计数。 |
| 出/入 | `out_valid, out_ready` | 两者均为 1 的上升沿传输一个结果。反压期间保持有效位和当前负载。 |
| 出 | `out_row, out_col, out_acc[31:0], out_fp32[31:0], out_last` | 行优先，从 (0,0) 至 (P−1,C−1)。out_acc 为补码 ACC32 观测值；out_fp32 为反量化的 IEEE 754 binary32 位模式。末元素的 out_last=1。 |

## 外围调用示例

以两个 K tile 合成一个输出块为例。

1. 写 bank 0 的 A、W，配置各列的指数。
2. 在 cmd_ready 有效时发 compute，选择 bank 0、first_tile=1。计算期间向 bank 1 写第二块。
3. 第二块写完且首块 compute_done 后，再发 compute，选择 bank 1、first_tile=0。此时可以复用 bank 0。
4. 末块 compute_done 后发 drain。外围用 out_ready 接收 P×C 个结果。下一输出块的首次 compute 再置 first_tile=1。

每个 bank 的写口按使能无条件写入。外围只向自己持有的 bank 写数据，计算 bank 在 compute_done 时释放。排出只读 ACC，两个操作数 bank 都可装载。外围负责短 M/N 边界的零填充和输出裁剪；短 K 直接设置 k_last。复位期间撤销写使能和命令，丢弃未完成的输出块；重新配置所需数据后以 first_tile=1 开始。

## 计算与排出

对每个 (t,c)，`out_acc = Σ_k A[t,k] × W[k,c]`，求和范围覆盖上次 first_tile 以来的所有 K tile。部分和采用模 2³² 累加；需要精确的有符号结果时，外围应使最终数学结果落在 INT32 范围内。同一输出块的所有 K tile 使用相同的数值尺度。

A8 使用旧 BSC 的补码规则。对负数先逐位取反，仅在最低二位组的系数上加一；该系数范围为 0…4。对固定 (k,g)，跨 P 个 token 的系数全部为零时可跳过。举例，A=−4 在最低组的系数为 4，符号为负，需要发射。前端按 K 地址递增，在每个 K 内按低组到高组遍历。每次只发射一个保留组；全零 K 行消耗一个扫描拍。每个 tile 的发射数量与 SRAM 输入字节数分别统计。

对称 PoT 量化下，如 A 的尺度为 2^a、W 第 c 列的尺度为 2^w，则配置 `cfg_exp[c]=a+w`。`out_fp32` 表示 `float32(out_acc × 2^cfg_exp[c])`，舍入方式为最近偶数，零输出为正零。此配置和输出均使用真正的反量化语义。旧 NPU 的 Q4/Q8 写回执行 bias、舍入与饱和；本核的输出格式定为 FP32。外围若需写回 raw ACC，应在带宽模型中按所选输出负载计费。

## 时序与存储边界

A 和 W 各有一个一写一读的同步 RAM，bank 位为物理地址的高位。每个 K 地址片上预读一次 A，保留的组触发同一 K 的 W 读请求。载荷寄存器随 valid 使用；复位主要清控制和有效位。first_tile 清零经命令寄存后送到各个 2×3 簇，首个乘积写 ACC 之前已完成清零。

PE 在第 1 个上升沿接受一组，在第 6 个上升沿提交到局部累加器，可连续每拍接收。读出第一级在每行每 32 列中选择并寄存一个 ACC，第二级在这些局部结果中选择。排出电路按发出的读请求预留 FIFO 空间，容纳两级 ACC 读取及四级反量化的在途结果。无背压时启动后每拍输出一个元素。

工程只有一个时钟域；OOC 目标 5 ns、clock uncertainty 0.2 ns，端口 max/min delay 为 1/0 ns。cmd_ready 为状态及复位的组合解码，out_valid 与输出负载来自小 FIFO 的指针和读口。OOC 脚本单列输入、内部和输出路径的 STA。文件清单位于 `v2/rtl/files.f`，路径相对仓库根目录。可移植仿真定义 `BG_PE_BEHAVIORAL`；综合使用真实 DSP48E1。
