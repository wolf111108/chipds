# 验证记录

## row32 连续通道映射

P8/C256/L32 下，每个反量化 lane 负责连续 8 个通道。按握手顺序，lane 16 先输出通道 128 的第 7 至第 0 行，再输出通道 129 的 8 行，直至通道 135。写回按 `channel = 8*lane + out_col` 恢复列坐标。

Icarus 整核回归检查了全部 2,048 个位置的 ACC32 和逐通道反量化 FP32，覆盖持续就绪、反压与同拍更新 scale。持续就绪时，每块 64 次输出握手，从接受 drain 到采样 `drain_done` 共 71 拍。P4/C10/L4 和 P4/C3/L7 另行覆盖尾 lane 与整路无效的掩码，P4/C13/L5 通过 Xilinx DSP48E1 UNISIM 模型回归。Phase P 的串行和双缓冲流式回放均按新列坐标逐项核对。

按上一版固定的底行 ACC 站点重新分组，lane 16 的候选输入从 8 个时钟区收至 X1Y1、X1Y2。32 路中有 16 路的输入各在一个区，其余 16 路各跨两个区。该统计描述已有 DSP 站点的分布。实际布线把 WNS 由旧映射 `874716a` 的 −1.288 ns 改善到连续映射的 −0.597 ns，失败端点由 5,579 降到 247，内部 setup 的违例全部集中在唯一横跨站点分带的 lane 12。后续 `908528d` 调整逻辑列到 DSP 栈的分配顺序后，lane 12 的底行跨度降到 10，row32 的 5 ns 约束首次通过（见下文“row32 serpentine 站点顺序后的 5 ns 布线：通过”）。[底行 ACC 站点来源](evidence/vivado_p8_c256_k768_5ns_row32_serpentine_908528d/acc_placement_plan.csv)

## 32 路通道优先排出

P8/C256/L32 的每个向量含 32 列同一个 token 的 ACC32 与 FP32；连续 8 个向量访问同一批列。测试按原始坐标与直接整数 GEMM、逐通道指数和 FP32 位模式对照。持续就绪时，64 次 PE 输入握手引起 64 次列组局部移位，8 个通道组各触发一次指数装入，每个反量化器合计装入 8 个指数。核心测试的 `drain_cycles` 从命令握手到采样 `drain_done`；单独的末结果接收沿比 `drain_done` 早一拍。历史标量回放的同口径指标为单平面 2,056 拍、四平面共 8,224 拍。

Icarus 整核测试以 K=19+7 两块连续累加后排出。在 P8/C256/L32 上，dense、skip、单独重映射 `weight_code` 均为 64 次连续结果握手，从 drain 命令到最后一次输出相隔 70 拍，到采样 `drain_done` 相隔 **71 拍**。在通道中段与末 token 定向插入反压后，输出共停 65 拍，排出增至 136 拍。每种工况核对全部 2,048 个 ACC 与 FP32，逐拍检查选中列移动和其余列保持。另用 Xilinx UNISIM DSP48E1 模型通过 P4/C9/L4、K=17+17+3 的整核校验。[目标阵列快速回归的完整计数](evidence/channel32_quick_p8c256.json)

```bash
python3 v2/sim/quick/row_profile.py --p 8 --c 256 --lanes 32 --k 19 --tiles 2 --last-k 7
```

下表是 Yosys 0.52 对 P8/C256 的 XC7 模块级资源映射。每个 PE 都保留原有的累加 DSP，通过 A:B 输入装入同列上一个 PE 的结果。新旧都使用 2,388 个 PE DSP。LUT 一栏仅计 LUT1…LUT6，FF 计 FDRE/FDSE；分布式 RAM 和移位寄存器单列。两组模块独立综合，VC709 整核利用率及 5 ns 裕量以新配置的 Vivado 布线报告为准。

| 模块 | LUT1…6 | FF | DSP48E1 | RAM32M / RAM64M | SRL16E |
|---|---:|---:|---:|---:|---:|
| 标量 PE 阵列（含读选择） | 46,626 | 37,707 | 2,388 | 0 / 0 | 1,712 |
| 32 路 PE 阵列（含位权、列组移位与底行选择） | 47,904 | 47,909 | 2,388 | 0 / 0 | 2,400 |
| 标量排出模块（含反量化与 FIFO） | 188 | 226 | 0 | 13 / 12 | 44 |
| 32 路通道优先排出模块（含指数表、反量化与 FIFO） | 4,887 | 6,209 | 0 | 416 / 0 | 1,024 |

排出模块在仓库根目录的资源复现命令如下。标量版将顶层换为 `v2_result_drain`，读取其对应源文件并去掉 LANES 参数。PE 阵列统计使用层次化映射；切换 `DRAIN_LANES=1/32` 分别对应标量和向量读出，历史标量数字取自改动前的 RTL。

```bash
yosys -p 'read_verilog -sv v2/rtl/v2_drain_enable_ff.sv v2/rtl/v2_dequant.sv v2/rtl/v2_row_drain.sv; chparam -set P 8 -set C 256 -set LANES 32 v2_row_drain; synth_xilinx -family xc7 -top v2_row_drain -flatten -noiopad -noclkbuf; stat'
yosys -p 'read_verilog -sv v2/rtl/v2_drain_enable_ff.sv v2/rtl/v2_pe*.sv; chparam -set P 8 -set C 256 -set DRAIN_LANES 32 v2_pe_array; synth_xilinx -family xc7 -top v2_pe_array -noiopad -noclkbuf; stat'
```

### row32 的 VC709 5 ns 布线：未通过（拥塞）

`--buffered-registered --row32` 在 `ed08666` 上以 5 ns 约束完整实现，流程在布线阶段终止，没有产生 `summary.csv`、`routed_timing.rpt` 或检查点。可布网络 165,424 条全部未布通，`route_status.rpt` 的 `# of unrouted nets` 与可布总数相同。日志给出的原因是拥塞：

```
ERROR: [Route 35-3] Design is not routable as its congestion level is 6.
Congested clusters found at Level 6  (Direction: North, South)
```

`placed_congestion.rpt` 中两个 6 级窗口都横跨约 60 个以上 CLB 行或列，主体是 `u_dut/u_core/u_v2_pe_array`；North 窗口的 RAMB 占 90%、DSP 占 100%，几乎没有可用布线资源。布局后的估算时序已显示问题：`opt_timing.rpt` 的 setup WNS 为 +0.733 ns，布局后降到 −1.262 ns（10,730 个失败端点），phys_opt 后仍为 −1.218 ns。资源为 42,211 个 LUT、65,032 个触发器、749 个 BRAM tile、2,388 个 DSP48E1，其中触发器比 scalar 片内寄存器版本（`fb080fe`）多 42%。[失败原始报告](evidence/vivado_p8_c256_k768_5ns_row32_ed08666/README.md)

因此 **row32 的功能与周期证据有效，但该版本未通过 200 MHz 物理验收**；此时 scalar 排出通路仍是唯一完成 5 ns 布线的配置（见下节）。本节保留为零布通的原始记录，row32 在后续版本逐步收敛，最终由 `908528d` 取得 5 ns。

### row32 ACC 列布局后的 5 ns 布线：布通但 setup 未收敛

`33a986b` 加入 `--acc-column-placement`，把每个输出通道的 8 个 ACC 固定在同一时钟区域、同一 DSP 列的连续站点。几何检查通过：`acc_adjacency_physopt_summary.csv` 记录 `adjacent_edges=1792`、`adjacent_percent=100.000`、`max_abs_dx=0`、`max_abs_dy=1`、`planned_cells=2048`、`loc_mismatches=0`，覆盖全部 1,792 条行间连接。

布局压力随之下降：**165,306 条可布网络全部布通，路由错误 0**（上一版为零布通），hold 也全部通过（WHS 0.000、0 个失败端点）。但 setup 明显恶化，由 `opt_timing` 的 +0.733 ns 降到布线的 −2.567 ns，27,474 个失败端点。分组报告中 setup 三组各 20 条违例（internal −2.185、input −2.567、output −0.626），through 与全部 hold 组为零。

新的最差路径是排出控制到 PE 累加器：

```
u_core/g_row_drain.u_row_drain/issuing_q_reg/C
  → u_v2_pe_array/g_pair[0].g_pack[0].u_cluster/g_row_acc[1]/g_col_acc[0]/u_acc/u_acc_dsp/OPMODE[1]
数据路径 6.224 ns：逻辑 0.345 ns（2 级）+ 布线 5.879 ns（94.5%）
```

即 ACC 纵向相邻之后，`u_row_drain` 的控制信号横跨整个 PE 阵列成为新瓶颈；`placed_congestion.rpt` 中三个方向的窗口主体都是 `g_row_drain.u_row_drain`（East 113%、South 112%、West 119%）。资源为 42,238 个 LUT、64,913 个触发器、749 个 BRAM tile、2,388 个 DSP48E1。[布线原始报告](evidence/vivado_p8_c256_k768_5ns_row32_acc_33a986b/README.md)

| 版本 | 可布网络 | 布通 | WNS | setup 失败 | WHS | hold 失败 |
| --- | ---: | --- | ---: | ---: | ---: | ---: |
| `fb080fe` scalar | 151,652 | 全通 | +0.009 | 0 | 0.000 | 0 |
| `ed08666` row32 | 165,424 | 0 条 | 未产生 | 未产生 | 未产生 | 未产生 |
| `33a986b` row32 + ACC 列布局 | 165,306 | 全通 | −2.567 | 27,474 | 0.000 | 0 |
| `874716a` + 移位控制寄存器 | 166,402 | 全通 | −1.288 | 5,579 | 0.000 | 0 |
| `1722bbf` + lane 连续映射 | 166,304 | 全通 | −0.597 | 247 | 0.000 | 0 |
| `908528d` + serpentine | 166,297 | 全通 | **+0.005** | **0** | 0.000 | 0 |

### row32 排空控制分发回归

针对上述排空控制路径，将下一拍移位的命令提前预留，并在每个输出列寄存一次。维护独立的物理寄存器实例可防止综合将同组列合并为一根远距离控制网。P8/C256 的 Yosys 0.52 XC7 映射中，逐个追踪全部 2,048 个 ACC 的 `OPMODE[0]`：旧设计有 8 个 LUT 驱动，每个连接 256 个端点；新设计有 256 个独立触发器，每个只连接本列的 8 个端点。Vivado 的实际位置检查见[实现报告说明](../impl/README.md)。

Icarus 的 P8/C256/L32 回归覆盖连续排空、组中和组尾反压、预留后复位及组首 scale 同拍写。连续就绪时，首个移位在 drain 命令后第 1 拍，64 个向量逐拍传输，第 71 拍观察到 drain_done。Xilinx DSP48E1 UNISIM 另外验证 P4/C9/L4 和 P2/C1/L32，分别覆盖部分填充的最后一组和单有效列。

### row32 移位控制寄存器化后的布线时序

同一源码在 VC709 上的 5 ns 实现仍完整布通（166,402 / 166,402，0 路由错误），hold 全部通过（WHS 0.000、0 个失败端点）。setup 由上一版 `33a986b` 的 −2.567 ns 改善到 **−1.288 ns**，失败端点由 27,474 降到 5,579（−80%）；布局阶段的改善更大，`placed_timing.rpt` 的 setup 失败端点从 11,545 降到 1,365。上一版的最差路径（`u_row_drain/issuing_q_reg → u_acc_dsp/OPMODE[1]`，−2.185 ns）已不在前 20 条中，说明控制高扇出确已切断。

新的最差路径方向相反，位于 ACC 读回：

```
u_v2_pe_array/…/u_acc_dsp/CLK → u_core/g_row_drain.u_row_drain/g_lane[16].sum_q_reg[25]/D
数据路径 5.078 ns：逻辑 0.506 ns（LUT6 + MUXF7）+ 布线 4.572 ns（90%）
```

`physopt_acc_shift_controls.csv` 记录 256 列各有一个唯一驱动触发器、每列 8 个 ACC 引脚；其中 109 列的触发器位于其 ACC 的时钟区域内，147 列不在，后者可能与剩余违例相关。资源为 42,558 个 LUT、65,594 个触发器、749 个 BRAM tile、2,388 个 DSP48E1。[布线原始报告](evidence/vivado_p8_c256_k768_5ns_row32_shift_874716a/README.md)

功能与周期未受该改动影响：同一 50% 派生输入的 streaming 回放给出与 `33a986b` 逐字段相同的 `measured_skip_fraction=0.500000`、`compute_speedup=1.942483`、`streaming_core_speedup=1.899184`，`totals` 全部字段一致。[回放原始结果](evidence/phasep_row32_bg50_874716a/README.md)

### row32 lane 连续通道映射后的布线时序

`1722bbf` 让 lane j 只负责通道 `8*j` 至 `8*j+7`。由于 ACC 列布局把同一通道的 8 颗 DSP 固定在同一 DSP 列的连续 Y 站点，这一改动等价于收窄每个 lane 的站点跨度：按 `acc_placement_plan.csv` 计算，每 lane 的 ACC 覆盖范围从旧交错映射的 X 平均 12.4 / Y 平均 173.2 个站点降为 6.5 / 30.4，32 路 Y 跨度中位数由 167 降到 22。

5 ns 实现仍完整布通（166,304 / 166,304，0 路由错误），hold 全部通过（WHS 0.000、0 个失败端点）。setup 由 `874716a` 的 −1.288 ns 改善到 **−0.597 ns**，失败端点由 5,579 降到 247（−95.6%）；布局阶段的收效更大，`placed_timing.rpt` 的 setup 失败端点从 1,365 降到 **47**（−96.6%）。

剩余违例分为两条路径族。`routed_setup_internal.rpt` 的 20 条违例目的端全部是 `u_core/g_row_drain.u_row_drain/g_lane[12].sum_q_reg[*]`（slack −0.597 至 −0.371），没有其他 lane：

```
u_v2_pe_array/…/u_acc_dsp/CLK（DSP48_X9Y8）
  → u_core/g_row_drain.u_row_drain/g_lane[12].sum_q_reg[5]/D（SLICE_X96Y268）
数据路径 4.560 ns：逻辑 0.508 ns（LUT6 + MUXF7）+ 布线 4.052 ns（88.9%）
时钟偏斜 −0.878 ns
```

原因是底行 ACC 站点存在两条纵向分带，切换点在 col 99→100（Y 从 191 跳到 11）。lane 12 负责的通道 96–103 恰好横跨该边界，Y 跨度 197，而第二大的 lane 24 只有 37、中位数 22，因此内部组只有 lane 12 失败。另一族是 `routed_setup_input.rpt` 的 −0.108 ns 量级违例，目的端是 `launch_q_reg[rst]` 驱动的各 cluster `clear_e5_reg/S` 与 `valid_e5_reg/R`（寄存器夹具的复位/控制分发，受 `DONT_TOUCH` 固定）。247 个失败端点全部位于 `core_clk` 域内，无跨时钟组。`acc_adjacency_physopt_summary.csv` 仍记录 `adjacent_percent=100.000`、`loc_mismatches=0`。资源为 42,550 个 LUT、65,407 个触发器、749 个 BRAM tile、2,388 个 DSP48E1。[布线原始报告](evidence/vivado_p8_c256_k768_5ns_row32_lane_1722bbf/README.md)

功能与周期同样未变：同一 50% 派生输入的 streaming 回放给出与 `874716a` 逐字段相同的三指标，`totals` 的 24 个字段全部一致。[回放原始结果](evidence/phasep_row32_bg50_1722bbf/README.md)

**row32 在本版仍差 −0.597 ns**，内部组只剩 lane 12 一路的读回树；全部 hold 与脉宽检查均已满足。单纯的 lane 到通道映射已不足以继续收敛，需要改变逻辑列到 DSP 站点的分配顺序（见下节）。

### row32 serpentine 站点顺序后的 5 ns 布线：通过

`908528d` 保留 lane 负责连续 8 个通道的映射，只改变逻辑列到 DSP 栈的分配顺序：先用原分位点选出存放 ACC 的 DSP 栈，再按时钟区域分配逻辑列，`X0` 带从 Y0 走到 Y9，进入 `X1` 后从 Y9 走回 Y0，各区域内部保留原有站点顺序，已有 LOC 的列沿用其站点。这样通道 99 与 100 从 `X0Y9` 直接接到 `X1Y9`，不再跨整个分带。`config.txt` 记录 `acc_stack_order=serpentine_after_quantiles`。

用上一版站点表复算，取第 7 行（底行，排空读出的那一行）的 DSP Y 坐标：

| 项 | `1722bbf` 顺序分配 | `908528d` serpentine |
| --- | ---: | ---: |
| lane 12 底行 Y 跨度 | 190 | **10** |
| 32 路最大底行 Y 跨度 | 190（lane 12） | **30**（lane 30） |
| 32 路底行 Y 跨度中位数 | 15 | 15 |
| 全部 8 行合计的最大跨度 | 197 | 37 |

底行中位数保持 15，说明改动只削掉异常值。`acc_adjacency_physopt_summary.csv` 仍记录 `adjacent_edges=1792`、`adjacent_percent=100.000`、`max_abs_dx=0`、`max_abs_dy=1`、`planned_cells=2048`、`loc_mismatches=0`，1,792 条列内连接仍全部纵向相邻。

5 ns 实现完整布通（166,297 / 166,297，0 路由错误），**setup、hold、脉宽三项全部通过**：

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.733 | 0.000 | 0 | −0.254 | 114,440 | 1.732 |
| `placed_timing.rpt` | **+0.043** | 0.000 | **0** | −0.424 | 17,261 | 1.732 |
| `physopt_timing.rpt` | +0.043 | 0.000 | 0 | −0.424 | 17,261 | 1.732 |
| `routed_timing.rpt` | **+0.005** | 0.000 | **0** | **0.000** | **0** | 1.732 |

关键变化是 **setup 在布局阶段就已收敛**（+0.043 / 0 个失败端点），布线只消耗 0.038 ns。上一版布局是 −0.952 / 47、布线恶化到 −0.597 / 247；本版反过来，布局给足裕量后布线不再产生新违例。八组分组报告全部零违例（首条 slack 分别为 setup internal +0.005、input +0.204、output +0.863、through +1.347；hold internal +0.049、input +0.056、output +0.000、through +0.165）。`stage.txt` 为 `complete`。

新增的 `routed_setup_endpoints.tsv` 按负 setup 端点列出各自最差路径，用于区分底行读出与同步复位两类违例；本版该文件只有表头，没有任何负 slack 端点。

最差内部 setup 路径已与排空通路无关，回到共享操作数 BRAM 的读出：

```
u_core/u_mm_tile_frontend/g_lane[10].g_present.u_mm_tile_ram_act/memory_reg/CLKARDCLK（RAMB36E1）
  → u_core/u_mm_tile_frontend/remaining_q_reg[10]/D（FDRE）
数据路径 4.700 ns：逻辑 2.077 ns（4 级：LUT4 + 3×LUT6）+ 布线 2.623 ns（55.8%）
时钟偏斜 −0.126 ns
```

上一版的两条失败路径族（`u_acc_dsp/CLK → g_lane[12].sum_q_reg` 与夹具复位到 `clear_e5_reg/S`）都已不在最差列表中。资源为 42,556 个 LUT、65,464 个触发器、749 个 BRAM tile、2,388 个 DSP48E1；各阶段耗时 opt 1 分 14 秒、place 4 分 56 秒、phys_opt 0 分 15 秒、route 7 分 45 秒。[布线原始报告](evidence/vivado_p8_c256_k768_5ns_row32_serpentine_908528d/README.md)

本版只修改 `v2/impl/*.tcl`，未触及 RTL，因此功能与周期与 `1722bbf` 完全相同，无需重跑 Phase P 回放。**row32 的 200 MHz 物理验收在 `908528d` 取得**，这是行并行排出通路首次通过 5 ns；scalar 排出通路（`fb080fe`）此前以 +0.009 ns 通过。

剩余裕量仅 +0.005 ns，工程上偏薄：换布线 seed 或电压温度档位后可能翻负。若需裕量，可对现有 `v2_buffered_registered_routed.dcp` 跑 post-route `phys_opt_design`（`v2/impl/physopt_postroute.tcl` 支持 report-only 模式），或对最差路径（`mm_tile_ram_act` RAMB36E1 → `remaining_q`，4 级 LUT）加一级流水。

## soft16 单平面 ACC16 配置

`151e9e9` 新增 `--soft16-plane` 配置（顶层 `v2_resident_registered`）：每次 `compute` 清零 16 位有符号累加器并计算一个 digit 平面，随后 `drain` 排出该平面的部分和；四个平面的部分和由核外按 1、4、16、64 加权求和。乘法继续使用 DSP packing，累加器用 `(* use_dsp = "no" *)` 放到 LUT。

单平面部分和上界按 K≤768、A8 幅值 ≤128、W4 幅值 ≤8 计算：plane 0 含负值 +1 补偿时单 K digit 最大为 4，上界 768×4×8 = **24,576**；plane 1–3 为 768×3×8 = 18,432。两者都在有符号 16 位范围内，与 `v2_pe_acc` 的 `signed [15:0] partial_q` 及 `run.py` 参考模型的逐平面断言一致。

**soft16 配置在 `151e9e9` 上功能与时序都未通过**，原始数据见[布线报告](evidence/vivado_p8_c256_k768_5ns_soft16_151e9e9/README.md)。功能问题已由后续 `a839c5e` 修复，5 ns 时序已由 `817a8c7` 取得（见下文"权重地址流水与分组后的 5 ns 布线：通过"）。

### 定向回归失败（已由 `a839c5e` 修复）

`python3 v2/sim/soft16/run.py --sim vcs` 在 `151e9e9` 上 dense 与 skip 两种模式均报：

```
Fatal: "v2/sim/soft16/tb_plane.sv", 56: tb_plane: at time 30012500 ps
bad result tile=1 plane=0 beat=0
```

tile 0 通过，tile 1 的 plane 0、beat 0 失败。`/tmp` 副本上的三组对照把范围收窄到 IA 半区基址：基址恒为 0 时通过，仅 W 基址非零时也通过，只有 IA 基址非零时失败。根因在 `v2/rtl/mm_tile_frontend.sv` 第 194–195 行——`pref_window_q`（6 位）存的是 `read_a_window`（10 位，基址加相对窗口的绝对值），而 `pref_last` 与 `window_q` 都需要相对窗口值；基址非零时比较永不成立，且权重行地址 `{window_q, lane_index}` 被带入基址偏移。基址为 0 时绝对值等于相对值，因此最简用例不显现。

上游 `a839c5e` 以同一行、同一改法修复（`pref_window_q <= read_a_window` → `pref_window_q <= next_window`）。修复后在同一 testbench 上两模式均通过：dense `PASS`（drains 20、issues 15,360、overlap 2,227），skip `PASS`（drains 20、issues 9,979、overlap 1,842），与定位阶段的副本探针逐项一致。[回归与探针日志](evidence/vivado_p8_c256_k768_5ns_soft16_151e9e9/README.md)

### `151e9e9` 的 5 ns 时序未收敛

`bash v2/scripts/run_route.sh --soft16-plane` 完整布通（102,719 / 102,719，0 路由错误），hold（WHS 0.000）与脉宽（WPWS +1.732）通过，但 setup 为 **WNS −1.545 ns、TNS −2,823.608、8,163 个失败端点**，`stage.txt` 为 `routed_timing_failed`。

| 阶段 | WNS | TNS | setup 失败 | hold 失败 |
| --- | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | **+0.741** | 0.000 | **0** | 124,928 |
| `placed_timing.rpt` | −1.571 | −1,911.382 | 2,866 | 24,517 |
| `physopt_timing.rpt` | −1.488 | −1,700.762 | 2,786 | 24,516 |
| `routed_timing.rpt` | **−1.545** | −2,823.608 | **8,163** | **0** |

`opt_design` 阶段完全通过，布局一落地即降到 −1.571，说明瓶颈在物理距离而非逻辑级数。8,163 个端点按终点聚合后，权重 BRAM 两个地址口合计 3,965 个（48.6 %）并包揽两个最差值：

| 类别 | 端点数 | 最差 slack |
| --- | ---: | ---: |
| weight RAM 写地址口 | 2,818 | −1.545 |
| PE cluster 其他 | 1,536 | −0.752 |
| weight RAM 读地址口 | 1,147 | −1.133 |
| row drain | 1,042 | −0.814 |
| PE 乘法 DSP 输入 | 965 | −0.793 |
| PE acc（LUT 加法器） | 478 | −0.462 |
| act RAM | 93 | −0.558 |

两条最差路径都终止于 `u_mm_tile_ram_weight` 的地址端口：内部组 5.709 ns 中逻辑 0.900 ns 含 3 个 `CARRY4`，对应第 174 行的 12 位基址加法 `weight_base + weight_read_addr`；输入组 5.263 ns 中逻辑仅 0.223 ns、布线 5.040 ns（95.8 %），是夹具寄存器到 BRAM 写地址口的纯距离。该 RAM 在 `HALF_BUFFERS` 下深度为 `(1<<12)+4096 = 8,192` 项 × 256 bit ≈ 2.0 Mibit（约 57 个 RAMB36），单一存储横跨大面积，两个端口都被远程驱动。值得注意的是 PE acc 的 LUT 加法器最差仅 −0.462 ns、只占 5.9 %，`use_dsp = "no"` 并未成为首要瓶颈。

资源为 54,289 个 LUT（12.53 %）、74,294 个触发器（8.58 %）、320 个 BRAM tile（21.77 %）、340 个 DSP48E1（9.44 %）。DSP 由 2,388 降到 340，减少量 2,048 正好等于原设计每输出通道一个的 ACC DSP。DRC 无 error，仅 `DPIP-1` 680 条（340 颗乘法 DSP 的输入未加流水，与端点分类中"PE 乘法 DSP 输入"类别同源）、`AVAL-4` 340 条与 `CFGBVS-1` 1 条警告。

### 权重地址流水与分组后的 5 ns 布线：通过

`817a8c7` 从两侧同时缩短权重 BRAM 的驱动距离。计算侧在用 `weight_base + weight_read_addr` 选出有效 K 后先把地址寄存一拍、下一拍读 BRAM，`digit`/`sign`/`plane`/`valid`/完成信号同步延迟一拍，其中完成信号由 `last_scheduled_q` 单独递延以保证空窗口也能结束命令。装载侧把 256 个通道分成 8 组、每组 32 通道（128 bit），每组用本地寄存的地址、写使能和数据驱动各自的 RAMB，并以 `dont_touch` 保留独立副本防止综合重新合并；8 组并行，装载接口仍为 128 B/拍，W 总容量仍为 1 MiB。

定向回归在大仓 RTL 上通过：dense `PASS`（drains 20、issues 15,360）、skip `PASS`（drains 20、issues 9,979），与上游预期一致；`overlapping_writes` 由 2,227/1,842 微调为 2,226/1,838，是读侧多一拍流水导致的相位平移，不影响功能断言。

5 ns 实现完整布通（103,744 / 103,744，0 路由错误），**setup、hold、脉宽三项全部通过**：

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.803 | 0.000 | 0 | −0.254 | 130,572 | 1.732 |
| `placed_timing.rpt` | **+0.115** | 0.000 | **0** | −0.386 | 25,664 | 1.732 |
| `physopt_timing.rpt` | +0.115 | 0.000 | 0 | −0.386 | 25,664 | 1.732 |
| `routed_timing.rpt` | **+0.152** | 0.000 | **0** | **0.000** | **0** | 1.732 |

setup 在布局阶段就已收敛（+0.115 / 0 个失败端点），布线反而把裕量提到 +0.152。`stage.txt` 为 `complete`，`routed_setup_endpoints.tsv` 只有表头。八组报告的违例端点均为 0（首条 slack 分别为 setup internal +0.152、input +0.351、output +0.281、through +1.954；hold internal +0.042、input +0.053、output +0.000、through +0.369）。

上一版的两条最差路径（计算侧读 W 地址 −1.545、装载侧写 W 地址 −1.133）都已不在任何分组报告的前 20 条中。新的最差路径回到 IA 存储读回：

```
u_mm_tile_frontend/g_lane[4].g_present.u_mm_tile_ram_act/memory_reg_0/CLKBWRCLK（RAMB36E1）
  → u_mm_tile_frontend/remaining_q_reg[4]/D（FDRE）
数据路径 4.627 ns：逻辑 2.015 ns（5 级：LUT2 + LUT6×4）+ 布线 2.612 ns（56.5%）
时钟偏斜 −0.020 ns
```

该形状与 row32 原配置 `908528d` 的最差路径相同，是共享操作数 BRAM 读出的固有结构，在权重侧解决后重新显现。资源为 54,349 个 LUT（12.55 %）、75,462 个触发器（8.71 %）、320 个 BRAM tile（21.77 %）、340 个 DSP48E1（9.44 %）；相比 `151e9e9`，LUT 增 60、寄存器增 1,168（对应 8 组各自的地址、写/读使能与 128 位数据副本），BRAM 与 DSP 不变。DRC 仍为 `DPIP-1` 680、`AVAL-4` 340、`CFGBVS-1` 1，无 error。[布线原始报告](evidence/vivado_p8_c256_k768_5ns_soft16_817a8c7/README.md)

| 指标 | `908528d` row32 原配置 | `151e9e9` soft16 | `817a8c7` soft16 |
| --- | ---: | ---: | ---: |
| 顶层 | `v2_buffered_registered` | `v2_resident_registered` | `v2_resident_registered` |
| 可布网络 | 166,297 | 102,719 | 103,744 |
| routed WNS | +0.005 | −1.545 | **+0.152** |
| setup 失败 | 0 | 8,163 | **0** |
| Slice LUT | 42,556（9.82 %） | 54,289（12.53 %） | 54,349（12.55 %） |
| Slice Register | 65,464（7.56 %） | 74,294（8.58 %） | 75,462（8.71 %） |
| Block RAM Tile | 749（50.95 %） | 320（21.77 %） | 320（21.77 %） |
| DSP48E1 | 2,388（66.33 %） | 340（9.44 %） | 340（9.44 %） |

**soft16 的 200 MHz 物理验收在 `817a8c7` 取得**：同时得到比 row32 原配置更好的裕量（+0.152 vs +0.005）、更少的 BRAM（320 vs 749）与更少的 DSP（340 vs 2,388）。加速比尚未重测：soft16 每个输出 tile 排出四次，row32 原配置的 `streaming_core_speedup = 1.8992` 不能直接沿用。

## 3 MiB 共享缓冲系统

### Vivado 2018.3 的 5 ns 基线

目标配置 P8/C256/K768 的首次整机 OOC 报告对应 RTL `45a5fc9`。131,926 个可布网络全部布通，路由错误为 0。setup WNS −2.029 ns、TNS −15,585.100 ns（21,540 个失败端点），hold WHS −0.544 ns、THS −9,166.063 ns（17,259 个失败端点）。脉宽裕量 +1.732 ns。Vivado 整机使用 1,097.5 个 BRAM tile（74.66%），其中共享缓冲占 1,024 个 RAMB36E1；DSP48E1 共 2,388 个。[原始报告](evidence/vivado_p8_c256_k768_5ns/README.md)。

| 路径 | 布线后测量 | RTL 调整位置 |
|---|---|---|
| 共享 BRAM 读出到本地 IA BRAM 写入 | 最差 setup −2.029 ns。数据路径 6.504 ns，其中布线 4.554 ns。前 20 条内部 setup 路径都从共享 BRAM 到本地操作数 RAM。 | 将共享区划分为页和页组，分级寄存读数据和选择信息，在本地写口前同时寄存整行、地址和写使能。 |
| 主机 `wr_word_addr[2]` 到共享 BRAM 的使能 | 最差 setup −2.028 ns。写保护比较和写使能处在同一条 5.974 ns 路径中，其中布线 5.298 ns。部分写地址位扇出达 1,034。 | 先在握手沿采样写事务，再按页组和页在本地分发。 |
| `cfg_exp` 到列指数 RAM | 最差输入 hold −0.544 ns；独立报告的最差内部 hold 为 +0.050 ns。 | 配置写地址、写数据和写使能一起打一拍，指数表读地址同步后移，保持首个输出和反压协议。 |

另一组 P2/C16/K64 报告测的是较早的直连核 `77b90e9`。2,726 条网络全部布通，setup WNS +0.990 ns、hold WHS −0.761 ns。[小阵列报告](evidence/vivado_p2_c16_k64_5ns/README.md)。

### 描述符入口与集成边界

相同 5 ns 约束下，RTL `980bd0e` 的 151,454 个网络全部布通。内部最差 setup / hold 为 +0.163 / +0.050 ns，全局为 −0.146 / −0.489 ns，分别有 26 / 1,012 个失败端点。整核占用 749.5 个 BRAM tile、2,388 个 DSP48E1。[布线与时序原文](evidence/vivado_p8_c256_k768_5ns_timing_fix/README.md)

本轮把描述符范围计算与校验拆到相邻两拍。接收沿保存完整的源区间与目标 bank，下一沿根据寄存值启动读取或报告错误。目标配置的 XC7 映射网表中，从 `load_k_last` 到第一层寄存器的组合路径止于 `act_end_q`、`weight_end_q` 和 `last_row_q` 的 D 端。原先到读地址 CE 和行计数器复位端的路径已切断。输入 hold 使用带发送、接收寄存器和板载时钟的实现入口复核。下表记录功能仿真，新的 200 MHz 物理时序以布线后的 `summary.csv` 为准。[两种实现入口](../impl/README.md)

### 片内寄存器边界与 200 MHz

同一 RTL `fb080fe` 分别以 OOC 接口预算和 `--buffered-registered` 片内收发寄存器两种边界实现。OOC 运行的 setup WNS 为 +0.014 ns、0 个失败端点，hold WHS 为 −0.489 ns、1,024 个失败端点；失败路径全部是输入端口直连触发器的保持时间，由 OOC 约束的 0.2 ns 不确定度与零 min delay 构成。[OOC 摘要](evidence/vivado_p8_c256_k768_5ns_buffered_fb080fe/README.md)

`--buffered-registered` 运行把每个核心端口位接到片内发射或采样触发器，并使用 VC709 的 H19/G18 差分时钟。151,652 个网络全部布通，195,269 个端点中仅 1 个 setup 失败（−0.004 ns），hold 失败为 0、最差余量 0.000 ns。输入侧最差 setup / hold 为 +0.310 / +0.054 ns。剩余失败路径是 16 K 稀疏窗口的预取控制，从 `remaining_q` 经三级 `CARRY4` 到第 1 路 IA BRAM 读使能，数据路径 4.543 ns，其中布线 3.511 ns。[寄存器边界报告](evidence/vivado_p8_c256_k768_5ns_registered_fb080fe/README.md)

在该检查点上再执行一次布线后 `phys_opt_design -directive ExploreWithHoldFix`，151,653 个网络全部布通，setup WNS 转为 +0.009 ns、失败端点 0，hold WHS 0.000 ns、失败端点 0，脉宽 +1.732 ns。八组分组报告全部达标：setup 内部分别为 +0.009 / +0.310 / +1.990 / +1.849 ns，hold 分别为 +0.050 / +0.054 / +0.000 / +0.186 ns（internal / input / output / through）。原先的预取使能路径转为 +0.025 ns，当前最差路径是同一 BRAM 的反向回环，+0.009 ns。资源不变：37,443 个 LUT、45,728 个触发器、749.5 个 BRAM tile、2,388 个 DSP48E1。[phys_opt 原文](evidence/vivado_p8_c256_k768_5ns_physopt_fb080fe/README.md)

该结果对应 200 MHz、P8/C256/K768 单一配置，组合了布线后物理优化。它以 `stage.txt=complete` 的 `summary.csv` 为准；`hold_output` 为 0.000 ns，选用更大阵列或上板前应重新布线并保留余量。

### 功能回归与资源映射

集成回归从 128 位共享写口输入矩阵，检查仅更新 IA、仅更新 W、乒乓装载与计算重叠、同 bank 互锁、源范围写保护、共享区末字以及非法描述符的原子拒绝。每个输出和稀疏发射数均由独立参考计算核对。

| 运行入口 | 检查规模 | 结果 |
|---|---|---|
| `bash v2/scripts/run_buffered.sh small iverilog` | P2/C33，19 行；另对 22,944 字的物理条带查分页、页组、末页及并发读写 | 7 个输出 tile、462 组 ACC/FP32 与 83 个独立条带读响应全部通过。仅 W 的对齐搬运从描述符接受到 done 共 26 拍。 |
| `bash v2/scripts/run_buffered.sh full verilator` | P8/C256/K768，完整 3 MiB 配置，每块遍历全部 768 行；覆盖写入与描述符同拍、在途复位及保留已接受的写入 | 7 个输出 tile，14,336 组 ACC/FP32 通过。仅 W 的对齐搬运共 775 拍，较上一版增加 1 拍，稳态每拍读出一行。 |

同一基线 `45a5fc9` 的 Yosys 0.52 XC7 映射为 793 个 RAMB36E1、0 个 RAMB18E1 和 2,388 个 DSP48E1。共享 SRAM 占 720 个，Vivado 2018.3 在该版本上为共享区推断了 1,024 个。实际 VC709 利用率采用上面的 Vivado 报告。[基线 Yosys 网表层级统计](evidence/buffered_xc7_stat.json)。

修订后以相同的 Yosys 0.52、XC7 和完整顶层参数综合，结构检查为 0 项错误。得到 89 个 RAMB36E1 和 1,320 个 RAMB18E1，折合 749 个 36 Kib 块；实际物理 tile 数取决于 Vivado 如何配对半块。共享区折合 676 块，本地操作数折合 73 块。相对 Yosys 基线，FDRE 从 39,600 增至 48,919，LUT1–6 合计从 52,242 增至 54,186，DSP48E1 两次均为 2,388 个。该版的 Vivado 实测见上面的 `980bd0e` 记录。[修订后 Yosys 网表层级统计](evidence/buffered_xc7_timing_fix_stat.json)。

从仓库根目录可用下列命令重做资源映射。Vivado 布局布线命令和相应的资源、时序检查见[实现说明](../impl/README.md)。

```bash
yosys -p 'read_verilog -sv v2/rtl/*.sv; synth_xilinx -family xc7 -top v2_buffered_gemm -noiopad -noclkbuf; stat'
```

## 直连计算核

以下计数对应计算核 `v2_gemm_core`。各入口从仓库根目录运行，参数和计数口径见 [接口](INTERFACE.md) 与 [快速测试说明](../sim/quick/README.md)。

| 项目 | 实际运行范围 | 结果 |
| --- | --- | --- |
| 单平面 K 掩码与双缓冲 | Icarus；P3/C5/K33、P8/C16/K1、P2/C1/K16、P4/C7/K65。各配置遍历四个平面，每个平面覆盖全部 256 种 A8，并检查 dense/skip、短窗口、复位与双 bank 并行读写 | 共完成 8,356 个 tile，逐项核对 110,279 次权重读取和对应 PE 发射 |
| DSP48E1 与 ACC32 | 同一 PE 记分板分别运行行为实现与 Xilinx UNISIM；P2/C34、P2/C35，含 2×3 整组及余列，跨 32 列读组 | 每个后端、每个形状各 138 次接受/退休；两轮清零后共核对 136 / 140 个 ACC。小配置整核另行比对 UNISIM 与行为模型的数值及周期 |
| FP32 反量化 | Python binary64 精确缩放后用 struct.pack 将参考值舍入到 float32；覆盖 INT32 极值、2²⁴ 附近中点、向指数进位、负指数和极端指数 | 1,105 组数值、原始整数和流水标签通过 |
| 小阵列整核 | P2/C7，K=17+17+3，bank 0→1→0，Icarus，对照同一 A/W、ACC32 与 FP32。独立四平面加权重建；另测全零、K=1、C=1 | dense、skip 和受反压的 skip 均通过；[周期快照](evidence/small_metrics.json) |
| 目标规模整核 | P8/C256，K=768+768，FP32；Verilator 5.032，行为 DSP、两块各 50% 共享组跳过 | 平面 0 每种模式核对 2,048 个输出，次块装载与首块计算在 dense/skip 下分别重叠 768/392 拍；四平面另行核对 2,048 个完整点积；[周期快照及向量 SHA256](evidence/full_metrics.json) |
| UVM | P4/C7/K17，Accellera IEEE UVM 2020.3.1、Verilator，开启断言；3 个种子，计算/排出中复位，交错写口、边界值和随机反压 | 共 4,032 个单平面输出逐项符合参考，三个种子均为零 error/fatal；[各 seed 结果](../sim/uvm/README.md) |
| 静态展开 | 行为顶层用 Verilator 5.032 的 --lint-only -Wall 检查默认和 P8/C256/K768；UVM 1.2 与 P4/C7/K17 完整 DUT 用 slang 展开 | 顶层两组无 lint 告警，UVM 展开无错误 |
| 带宽模型 | 3 个独立手算测试，检查双 bank 复用、窄链路、P8/C256/K768 写口上限。用实测 JSON 重算 384 B/cycle | 全部通过，单列模型和 RTL 周期 |
| Vivado / VCS | 首轮 P8 缓冲系统和 P2 直连核分别采用不同 RTL 版本，详细参数见本页的 Vivado 基线；服务器的 VCS 测试对应 `77b90e9` | [VCS 原始记录](evidence/vcs_sim/README.md)。本轮 RTL 的 5 ns 验收以重新布局布线的报告为准。 |

### Phase P 真实输入回放

`v2/sim/phasep` 把 SmolVLA Expert 的 Phase P trace 逐 tile 送进 `v2_gemm_core`，用同一组真实 A8/W4 各跑一次 `skip_enable=0/1`。trace 为 `data/2026-11-24_phaseP_expert-gate-inputs/trace/`（29 MB，不入库）；模块 `expert.layers.0.mlp.gate_proj`，M=50、K=720、N=2048，P=8、C=256、K_MAX=768。三项入口分别为 `survey`、`smoke`、`full`，见 [Phase P 说明](../sim/phasep/README.md)。

| 阶段 | 实际运行范围 | 结果 |
| --- | --- | --- |
| `survey` | CPU 侧复核文件哈希、A8 与整数 GEMM，按 P 个 token 共享 K 的规则预测各平面发射数 | `dense_issues=1,612,800`、`predicted_sparse_issues=1,176,960`、`predicted_skip_fraction=0.270238` |
| `smoke` | 第 0 步两个输出 tile（含仅 2 个有效 token 的尾块），四平面 × dense/skip | 2,560 个有效输出与 `normal_i32` 逐元素相等；`compute_speedup=1.3820`、`serialized_core_speedup=1.0610` |
| `full` | 10 步 × 56 输出 tile × 4 平面 × 2 模式，共 2,240 条单平面命令 | 每种模式 1,024,000 个有效输出全部匹配；`measured_skip_fraction=0.270238`、`compute_speedup=1.3524`、`serialized_core_speedup=1.0573` |

`full` 的周期总量：`issued_groups` 1,612,800 → 1,176,960，`compute_cycles` 1,632,960 → 1,207,440；`local_load_cycles`（1,612,800）与 `drain_cycles`（4,605,440）在两种模式下相同，因此 `end_to_end_cycles` 只从 7,853,440 降到 7,427,920。逐平面跳过率为 1.32% / 2.33% / 10.63% / 93.81%（平面 0…3），各平面发射数与 `issue_prediction.csv` 逐项相等。[原始 CSV、JSON 与索引](evidence/phasep_full_817e6f6/README.md)

测量边界为 `v2_gemm_core` 直连本地双 bank SRAM，行为级 DSP，输出端持续就绪。DDR 传输、3 MiB 共享缓冲装载器与整策略调度不在该边界内。

### 同一 trace 的 row32 连续回放

`d6957a0` 起 `smoke` 与 `full` 默认使用 row32 且 `--schedule streaming`：全部 tile 共用一条仿真时间线，dense、skip 各运行一次，计算一个 tile 时向另一 bank 装载下一个。周期以首块首次 SRAM 写入计到末块 `drain_done`。

| 配置 | `measured_skip_fraction` | `compute_speedup` | 核级加速比 |
| --- | ---: | ---: | ---: |
| scalar `817e6f6`，serialized | 0.270238 | 1.3524 | 1.0573（`serialized_core_speedup`） |
| row32 `ed08666`，serialized | 0.270238 | 1.3524 | 1.2577（`serialized_core_speedup`） |
| row32 `d6957a0`，streaming | 0.270238 | 1.3524 | **1.3410**（`streaming_core_speedup`） |

三者的发射数与计算周期完全相同，差异只来自排出与装载如何计入。row32 把每个 tile 的排出从 2,056 拍降到 71 拍；streaming 再把 560 次装载中的 559 次与计算或排出完全重叠，仅首块冷启动的 720 拍未重合（`load_compute_overlap_cycles` 363,420、`load_drain_overlap_cycles` 39,060、`load_unoverlapped_cycles` 720）。`pe_stall_cycles` 全程为 0。每种模式仍是 1,024,000 个有效输出全部匹配 `normal_i32`。[原始 CSV、JSON 与索引](evidence/phasep_row32_d6957a0/README.md)

### 50% 跳过率的派生输入

`33a986b` 增加了按目标跳过率派生输入的开关。对每个最多 8 个有效 token 的组固定一个 K 位置和一个 digit 平面，把组内该平面系数一起置零；K=720 时每组有 2,880 次发射机会，50% 对应 1,440 个零组。工具保留已有的零组、随机补足差额，再重建合法 A8，dense 与 skip 共用同一份派生输入。

| 输入 | `measured_skip_fraction` | `issued_groups`（dense → skip） | `compute_speedup` | `streaming_core_speedup` |
| --- | ---: | --- | ---: | ---: |
| 真实 `gate_proj` 轨迹 | 0.270238 | 1,612,800 → 1,176,960 | 1.3524 | 1.3410 |
| 匹配 50% 的派生输入 | **0.500000** | 1,612,800 → **806,400** | **1.9425** | **1.8992** |

两组的 dense 侧完全相同（1,632,960 计算拍、1,673,441 端到端拍）。派生后 skip 的计算拍降到 840,656、端到端降到 881,137，冷启动 tile 从 3,034 降到 2,287 拍，相邻完成间隔均值从 2,226.99 降到 1,572.18 拍。`bg_injection_audit.json` 记录 `achieved_skip_fraction=0.5`、`native_skip_fraction=0.2702380952`、`changed_a8_elements=178,285`，以及 70 个 token 组各自的派生前后逐平面零组数。[原始 CSV、JSON 与索引](evidence/phasep_row32_bg50_33a986b/README.md)

真实采集的组间跳过率为 23.44%～38.06%，全部低于 50%，因此完整回放比原始采集再少发射 370,560 次。两组应分别标为「真实 `gate_proj` 轨迹」和「匹配全模型平均跳过率的派生输入」；后者回答同一硬件在 50% 稀疏率下能加速多少，逐层与逐平面的真实分布仍需全模型轨迹测量。

## soft16 完整回放与带宽扫描

`5303e3a` 删除了 `v2_buffered_gemm` 及其寄存器顶层、集成 testbench 与 `run_buffered.sh`，新增 `v2/sim/soft16/measure.py`、`tb_stream.sv` 直接驱动 soft16 core，并在 `run_route.sh` 增加 `--soft16-core` 生成 core-only OOC 网表。

完整 560 tile 回放在 dense 与 skip 两种模式下各跑一次连续仿真，逐拍核对 32 路 ACC、FP32、坐标与 lane mask，并核对发射数、排出数与装载行数。`workload.json` 记录 `checked_previous_outputs=true`，即 560 个 tile 全部坐标的四平面加权和已与旧版已验证的 `rtl_outputs.mem` 逐位比对通过。[原始结果](evidence/soft16_stream_5303e3a/README.md)

| 指标 | dense | skip |
| --- | ---: | ---: |
| 端到端周期 | 1,794,961 | 1,002,657 |
| 延迟 | 8.9748 ms | 5.0133 ms |
| `compute_cycles` | 1,635,200 | 842,896 |
| `drain_cycles` | 159,040 | 159,040 |
| `load_only_cycles` | 720 | 720 |
| PE 利用率 | 89.85 % | 80.43 % |
| 有效吞吐 | 82.15 GMAC/s | 147.07 GMAC/s |
| **端到端加速比** | 1.0 | **1.79020** |

`drain_cycles` 与 `input_rows` 两种模式完全相同（159,040 / 403,200），差异全部来自 `compute_cycles`，符合"每块装载一次、四平面各排出一次"的协议。四项互斥周期相加与端到端一致。

七点带宽扫描的 14 次仿真全部通过，32 / 64 / 128 GB/s 三档周期与计数逐位相同（200 MHz 下物理上限 27.2 GB/s）：

| GB/s | 2 | 4 | 8 | 16 | 32 | 64 | 128 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 加速比 | 1.00026 | 1.00051 | 1.30890 | 1.78981 | **1.79020** | 1.79020 | 1.79020 |
| dense 延迟 ms | 27.4336 | 13.7248 | 8.9834 | 8.9773 | 8.9748 | 8.9748 | 8.9748 |

拐点在 8→16 GB/s。低带宽下两种模式装载量相同（403,200 行），跳过无法带来收益，2 GB/s 仅 1.0003×。

**加速比由 row32 原配置的 1.8992 降到 1.7902**（−5.7 %）。原因是 soft16 每个输出 tile 排出四次，560 tile 的 drain 次数由 560 增到 2,240，排出周期总量由 39,760 增到 159,040；计算周期的减少不足以抵消。

### core-only OOC 实现未收敛

`bash v2/scripts/run_route.sh --soft16-core` 完整布通（100,211 / 100,211，0 路由错误），脉宽通过，但 setup 与 hold 均未满足：setup WNS **−0.022 ns**（1 个端点），hold WHS **−0.761 ns**（6,749 个端点）。

| 阶段 | WNS | setup 失败 | WHS | hold 失败 |
| --- | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.757 | 0 | −0.761 | 42,843 |
| `placed_timing.rpt` | −0.209 | 1 | −0.761 | 26,043 |
| `physopt_timing.rpt` | +0.009 | 0 | −0.761 | 26,045 |
| `routed_timing.rpt` | −0.022 | 1 | −0.761 | 6,749 |

setup 的唯一端点形状与板级版本一致（`u_mm_tile_ram_act` RAMB36E1 → `remaining_q_reg[7]`，4.794 ns 中逻辑 2.015、布线 2.779）。hold 全部来自裸输入端口到 RAM 写地址的路径，例如 `cfg_col[0]` → `g_lane[0].scales_reg` 的 0.510 ns 纯走线；`core_ooc.xdc` 对全部输入用 `set_input_delay -min 0.000`，端口不带保持预算，因此 fast corner 无法满足。`routed_hold_internal.rpt` 的违例条数为 0。

因此该 OOC 网表不能作为"时序已收敛"的功耗依据，如需引用须同时标注 −0.022 / −0.761。

### 功耗步骤失败

`python3 v2/sim/soft16/measure.py power` 在第一步导出网表即失败：

```
"if {[get_property NAME [current_design]] ne "v2_gemm_core"} {
    error "Expected a core-only v2_gemm_core routed checkpoint"
}"
    (file "v2/sim/bandwidth/power.tcl" line 3)
```

独立只读探针检查同一 DCP，`open_checkpoint` 后设计名为 **`checkpoint_v2_gemm_core_routed`**（Vivado 取 `checkpoint_<文件名>`），严格相等判断永不成立；时钟检查（唯一 `core_clk`、5.000 ns）本身通过。这是脚本与 `open_checkpoint` 行为不兼容，与 RTL 无关。功耗数值尚未取得，`power.csv` 与第四幅图未生成。该问题已在 `a4d9244` 修正（改为 `ni {v2_gemm_core checkpoint_v2_gemm_core_routed}` 列表判断）。

### 64 路反量化器：加速比 1.8511 与 5 ns 通过

`a4d9244` 把 soft16 的默认排空路数由 32 改为 64，每路负责 4 个连续输出通道（lane j 负责通道 `4*j` 至 `4*j+3`），一个 `8×256` 平面由 64 拍降到 32 拍排出。`measure.py` 新增 `cycles_per_drain` 与 `drain_lanes` 两列便于核对。

定向回归通过：dense / skip 各 20 次 drain，issues 15,360 / 9,979。

| 项 | 32 路（`817a8c7`） | 64 路（`a4d9244`） | 变化 |
| --- | ---: | ---: | ---: |
| `cycles_per_drain` | 71 | **39.0** | −45.1 % |
| `drain_cycles`（560 tile，2,240 次 drain） | 159,040 | **87,360** | −71,680 |
| dense 端到端周期 | 1,794,961 | **1,723,281** | −71,680 |
| skip 端到端周期 | 1,002,657 | **930,977** | −71,680 |
| **端到端加速比** | 1.79020 | **1.85105** | +0.0609 |

两种模式各减少 71,680 拍，正好等于排出周期的减少量，说明排出收益全部转化为端到端改善。

七档带宽扫描 14 点全过，32 / 64 / 128 GB/s 三档逐位相同：

| GB/s | 2 | 4 | 8 | 16 | 32 | 64 | 128 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 加速比 | 1.00026 | 1.00051 | 1.25679 | 1.85059 | **1.85105** | 1.85105 | 1.85105 |
| dense 延迟 ms | 27.4330 | 13.7242 | 8.6250 | 8.6189 | 8.6164 | 8.6164 | 8.6164 |
| dense PE % | 29.40 | 58.76 | 93.50 | 93.56 | **93.59** | 93.59 | 93.59 |

饱和吞吐 dense 85.57 GMAC/s、skip 158.39 GMAC/s。dense PE 利用率由 32 路的 89.85 % 升到 93.59 %，即排出不再是尾部瓶颈。值得注意的是 **8 GB/s 档加速比由 1.30890 降到 1.25679**：64 路 skip 计算完成更早，更早回到等待输入状态，`load_only_cycles` 由 370,738 升到 442,290（+71,552），几乎抵消排出节省的 71,680 拍；该权衡只出现在带宽受限区间，16 GB/s 起消失。

VC709 5 ns 实现完整布通（113,385 / 113,385，0 路由错误），setup、hold、脉宽三项全部通过：

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.803 | 0.000 | 0 | −0.254 | 150,204 | 1.732 |
| `placed_timing.rpt` | **+0.131** | 0.000 | **0** | −0.394 | 31,665 | 1.732 |
| `physopt_timing.rpt` | +0.131 | 0.000 | 0 | −0.394 | 31,665 | 1.732 |
| `routed_timing.rpt` | **+0.146** | 0.000 | **0** | **0.000** | **0** | 1.732 |

`stage.txt` 为 `complete`，`routed_setup_endpoints.tsv` 只有表头，八组报告违例均为 0（全局限值 +0.146 出现在 input 组，内部组 +0.156）。最差路径仍是组内地址寄存器到本组 BRAM：`g_weight_group[5].rd_row_q_reg[11]` → `u_mm_tile_ram_weight/memory_reg_7/ADDRBWRADDR[13]`，4.009 ns 中逻辑 0.259 ns（0 级）、布线 3.750 ns（93.5%），即 `817a8c7` 引入的结构，64 路未新增瓶颈。

资源为 59,860 个 LUT（13.82 %）、83,193 个触发器（9.60 %）、320 个 BRAM tile（21.77 %）、340 个 DSP48E1（9.44 %）。相比 32 路，LUT +5,511、寄存器 +7,731（64 路反量化与指数表），BRAM 与 DSP 不变，裕量几乎持平（+0.152 → +0.146）。DRC 无 error，仍为 `DPIP-1` 680、`AVAL-4` 340、`CFGBVS-1` 1。[扫描与布线原始报告](evidence/soft16_l64_a4d9244/README.md)

| 指标 | `908528d` row32 原配置 | `817a8c7` soft16 L32 | `a4d9244` soft16 L64 |
| --- | ---: | ---: | ---: |
| 排出路数 / `cycles_per_drain` | 32 / 71 | 32 / 71 | **64 / 39** |
| routed WNS | +0.005 | +0.152 | **+0.146** |
| setup 失败 | 0 | 0 | **0** |
| Slice LUT | 42,556（9.82 %） | 54,349（12.55 %） | 59,860（13.82 %） |
| Block RAM Tile | 749（50.95 %） | 320（21.77 %） | 320（21.77 %） |
| DSP48E1 | 2,388（66.33 %） | 340（9.44 %） | 340（9.44 %） |
| **端到端加速比** | **1.8992** | 1.7902 | **1.8511** |

64 路把 soft16 的加速比从 1.7902 拉回 1.8511，与 row32 原配置差距缩小到 2.5 %，同时保持 BRAM 749→320、DSP 2,388→340 的资源优势。

### 64 路的 core-only OOC：setup 通过，hold 未收敛

`bash v2/scripts/run_route.sh --soft16-core` 为功耗步骤生成裸 core 网表。完整布通（107,592 / 107,592，0 路由错误），**setup 通过**，但 hold 未收敛：

| 阶段 | WNS | setup 失败 | WHS | hold 失败 |
| --- | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.941 | 0 | −0.761 | 56,465 |
| `placed_timing.rpt` | −0.026 | 4 | −0.761 | 29,497 |
| `physopt_timing.rpt` | −0.026 | 2 | −0.761 | 29,498 |
| `routed_timing.rpt` | **+0.005** | **0** | **−0.761** | **7,719** |

setup 由布局后的 −0.026（4 个端点）经 phys_opt 减到 2 个，布线阶段全部消除并转为 +0.005；`routed_setup_endpoints.tsv` 只有表头。最差 setup 路径为 +0.005 ns，是 IA 存储读使能分发（`remaining_q_reg[4]` → `g_lane[3]...u_mm_tile_ram_act/memory_reg_0/ENBWREN`，4.404 ns 中逻辑 0.811、布线 3.593），与板级形状一致。

hold 的 WHS 在四个阶段**恒为 −0.761**，说明它与布局布线无关。`routed_hold_internal.rpt` 与 `routed_hold_output.rpt` 均为 0 条违例，20 条全部在 `routed_hold_input.rpt`：最差为 `cfg_col[0]` → `g_lane[0].scales_reg` 的 0.510 ns 纯走线（逻辑 0 级），因为 `core_ooc.xdc` 对全部输入用 `set_input_delay -min 0.000`，端口不带保持预算，fast corner 下无法满足 0 ns 要求。该 −0.761 与 32 路 OOC 逐位相同，进一步证明它与排空路数无关。

资源为 58,667 个 LUT（13.54 %）、77,818 个触发器（8.98 %）、320 个 BRAM tile（21.77 %）、340 个 DSP48E1（9.44 %）；相比板级 64 路（59,860 / 83,193），OOC 少了寄存器夹具故 LUT −1,193、寄存器 −5,375，BRAM 与 DSP 相同。DRC 无 error。

**该网表不能视为时序闭合**，只能作为功能活动 SAIF 来源；引用基于它的功耗数值时必须同时标注 setup +0.005 / hold −0.761。若要真正闭合，应在 `core_ooc.xdc` 中为输入端口加入正的 `set_input_delay -min`（模拟上游寄存器保持预算），无需改 RTL。[OOC 原始报告](evidence/soft16_l64_ooc_a4d9244/README.md)

### 裸核 hold 修复尝试：WHS 不变，setup 转负

`bash v2/scripts/route_standalone_core.sh` 复现了上面的基线（+0.005 / −0.761 / 7,719 / 107,592，与 `a4d9244` 逐位相同）。随后 `v2/impl/repair_core_hold.tcl` 打开该 routed DCP，在**未改动任何约束**的前提下跑 `phys_opt_design -directive ExploreWithAggressiveHoldFix`：

| 阶段 | WNS | setup 失败 | WHS | hold 失败 | 布线 |
| --- | ---: | ---: | ---: | ---: | --- |
| `baseline` | +0.005 | 0 | **−0.761** | 7,719 | 107,592 / 107,592，0 错误 |
| `postopt` | **−0.645** | **132** | **−0.761** | 7,334 | 108,374 / 108,374，0 错误 |

优化器插入 391 个 LUT1（ZHOLD），自报 **`WHS Gain = 0.000 ns`**、`THS Gain 151.601`、耗时 27 分 45 秒；setup 由通过转负，脚本按设计拒绝写出新 DCP（exit 1）。

**为什么 WHS 不动**：最差路径 `cfg_col[0]` → `scales_reg` 写地址的固定开销为 RAMD32 `WADR0` 保持时间 0.499 + 时钟不确定度 0.235 + DCD−SCD 0.537 = **1.271 ns**，而数据通路只有 0.510 ns 纯走线。即使把走线降为 0，slack 仍是 −1.271 ns。其中 DCD−SCD 是 OOC 建模产物——裸输入端口 `SCD = 0`，而目标 FF 的时钟网络有 0.537 ns 插入延迟；Vivado 同时报 `[Timing 38-242] HD.CLK_SRC of clock port "clk" is not set` 提示这一偏差。

按终点归类（`baseline_hold.tsv` / `postopt_hold.tsv` 全量）：scales RAM 写地址 2,048 → 2,048、scales RAM 数据 448 → 448、IA BRAM 1,728 → 1,728、weight 写流水 2,264 → 2,264，**四大类 6,488 个（84 %）一个未动**；唯一改善是 `cfg_col[3]`/`cfg_col[4]` 驱动的 `exp_q` 寄存器 448 → 60（−388），并新增 5 个 PE 内部违例（−0.008 ~ −0.013）。

setup 转负的根因正是这次修复本身：20 条最差 setup 违例**全部落在同一批 `g_lane[*].exp_q_reg[*]/D`**，最差 −0.645 ns 的路径末段是一个 LUT1 `_buf`（0.569 ns）——即插入的 ZHOLD 缓冲。等于是用同一端点的 setup 换 hold，交换比 0.650 ns setup : 388/7,719 hold。

结论：**在 `set_input_delay -min 0.000` 下这条 hold 缺口不可修**，继续在核内插延迟无效。下一步应改接口预算（正的 `-min` 或虚拟时钟 + 带 latency 的上游时钟），或确认裸核 OOC 的该缺口是否只是 OOC 建模产物。资源代价：Slice LUT 58,667 → 59,048，BRAM / DSP / 寄存器不变。[hold 修复原始报告](evidence/soft16_core_holdfix_4cf082f/README.md)

### `cfg` 路径的 setup/hold 配对审计

`v2/impl/audit_cfg_timing.tcl` 只读地配对裸核与寄存顶层中的同一配置接收端，回答「`cfg_col[0]` 这条短路径自身还有多少 setup 余量」：

| 组 | 类型 | slack | 起点 → 终点 |
| --- | --- | ---: | --- |
| `bare_cfg_col` | hold | **−0.761** | `cfg_col[0]` → `g_lane[0].scales_reg_0_3_0_5/RAMA/WADR0` |
| `bare_cfg_col` | setup | **+3.730** | 同上 |
| `bare_exp_all` | hold | **−0.380** | `cfg_col[4]` → `g_lane[23].exp_q_reg[6]/D` |
| `bare_exp_all` | setup | **+0.709** | `cfg_we` → 同上 |
| `registered_equivalent_ram` | hold | **+0.186** | `launch_q_reg[cfg_col][0]/C` → `g_lane[24].scales_reg_0_3_6_6/RAMA/WADR0` |
| `registered_equivalent_ram` | setup | **+3.008** | 同上 |

**`cfg_col[0]` 自身的 setup 裕量为 +3.730 ns，是 0.761 ns 缺口的 4.9 倍**，且路径为纯走线、0 逻辑级、两端同属一根 1,024 扇出 net；该位在 `baseline_hold.tsv` 中恰有 1,024 条违例、终点全为 `scales_reg…WADR0/ADR0`，不进入 `exp_q` 组合锥。所以只给这两根地址线串延迟在算术上成立（0.761 后仍余 2.969）。

反之，`g_lane[23].exp_q_reg[6]/D` 的**末级同一个 LUT6** 同时接收 `cfg_col[4]`（`.I4`）与 `cfg_we`（`.I1`），setup 只剩 0.709、hold 已 −0.380，两侧见底。这解释了上一节 `ExploreWithAggressiveHoldFix` 的失败：它插入的 LUT1 贡献 0.569 ns，已超出 0.709。

寄存顶层同一等效端点 hold **+0.186**、setup **+3.008**（整体 WNS +0.146 / 0 失败）。相对裸核恢复 **+0.947 ns**，分解为时钟偏斜 −0.340、不确定度 −0.035、RAMD32 保持时间 −0.238（required 共 −0.613）加数据通路 +0.334；主因是时钟通路对齐，而非布线改善。引用时须同时注意两点：裸核 hold 按 **Slow** corner、寄存按 **Fast** corner 分析；且寄存侧端点是 `g_lane[24]` 的等价 RAM，不是 lane 0 原引脚。寄存整体 WNS 由 `launch_q_reg[rst]/C` → `u_PE…/valid_e5_reg/R` 决定，`cfg_col` 在真实集成中不是关键路径。

覆盖范围有限：本次只审计 4 组，裸核侧仅 `cfg_col` 有 `max` 数据，其余 `cfg_exp`（448）、`act_*`（1,728）、`weight_*`（2,264）、`rst`（750）等分组未审计，结论不可外推。[配对审计原始报告](evidence/soft16_cfg_timing_audit_37b37ed/README.md)

### scale RAM 写地址缓冲的定向对照实验：目标支路清零，整体仍未闭合

`v2/scripts/try_scale_write_hold.py` 先对 `cfg_col[0]`、`cfg_col[1]` 的全部 1,024 个 scale RAM 端点做全扇出审计，再用临时 RTL 副本在每 8 个 lane 的两个地址位上各插一个恒等 `LUT1`（`DONT_TOUCH`，共 16 个），按原 5 ns、输入 `-min 0 / -max 1 ns` 重新布局布线。仓库 RTL **未修改**。

审计结果确认了筛选前提：两位各 1,024 个端点**全部** hold 失败，最差 hold −0.761 / −0.755，而全扇出最差 setup 就是 +3.730 / +3.732——与上一节 lane 0 单引脚的值完全一致，说明 lane 0 本来就是最差端点。

| 项 | baseline（`aa195d0`） | 本次实验 | 判定 |
| --- | ---: | ---: | --- |
| 目标支路 hold 失败 | **2,048** | **0** | ✅ 清零 |
| 目标支路最差 hold | −0.761 / −0.755 | **+0.065 / +0.108** | ✅ |
| 目标支路最差 setup | +3.730 / +3.732 | +0.365 / +0.677 | ✅ 仍为正 |
| 全局 hold 失败 | 7,719 | **5,622** | ✅ −2,097 |
| 全局 WHS | −0.761 | **−0.544** | ✅ +0.217 |
| 全局 WNS | +0.005 | **−0.017** | ❌ |
| setup 失败端点 | 0 | **1** | ❌ |
| 布线 / 脉宽 | 107,592 全通 / 0 | 107,705 全通 / 0 | ✅ |
| Slice LUT / LUT1 | 58,667 / 275 | 58,753 / **292（+17）** | 16 个缓冲确实进了网表 |

hold 收益约 0.83 ns、setup 代价约 3.1–3.4 ns（比约 1 : 4），但 setup 未见底——因为该支路原始裕量本是缺口的 4.9 倍。这与上一轮 `ExploreWithAggressiveHoldFix` 用**同一端点** setup 换 hold 的做法本质不同：这里是拿一条纯走线支路的富余 setup 去换 hold。

**唯 1 的 setup 违例与本次改动无关**：`routed_setup_endpoints.tsv` 只有 `u_mm_tile_frontend/remaining_q_reg[7]/C` → `u_mm_tile_frontend/g_w_pipeline.g_weight_group[5].rd_row_q_reg[8]/D`，−0.017 ns，9 级逻辑、route 占 4.652 ns 中的 3.721（80 %）。它在权重读流水线，与 `g_row_drain` 无交集；baseline 的 WNS +0.005 也出自同一模块的另一条路径（`remaining_q_reg[4]` → IA BRAM `ENBWREN`），故属重新实现带来的布局噪声。

按全量 5,622 条端点归类（`after_hold_endpoints.tsv`），**只有写地址一组被消除**，其余原位：weight 流水 2,264（最差 −0.489）、**IA BRAM 1,728（最差 −0.544，`act_data[0]` → `memory_reg_0/DIADI[0]`）**、`rst` 等控制 734、scales 数据 448、`exp_q` 448。因此全局 WHS 已从 `cfg_col` 转移到 **IA BRAM 写数据组**，其形状与本次修好的支路同构（0 逻辑级、纯走线 0.510 ns）。

结论：该技巧**有效且可复用**，但只对 setup 富余的纯走线支路成立；`exp_q` 那组（hold −0.415 / setup 0.709）两侧见底，缓冲方案不适用。本实验的 RTL 改动未进入仓库，转正需补完整功能回归。[定向实验原始报告](evidence/soft16_scale_addr_hold_6ab991b/README.md)

### IA BRAM 写数据缓冲的定向对照实验：数据组清零，地址组顶上来

`v2/scripts/try_ia_write_hold.py` 在上一轮 scale 地址变体的 routed DCP 上，先对 `act_*` 到 IA BRAM 的全部路径做全扇出审计，再用临时 RTL 副本对 64 位 `act_data` 每位每四个 K 位置各插一个 `DONT_TOUCH` LUT1（`WINDOW_SIZE=16`、`8*P=64` → 4 组 × 64 = **256 个**），按原 5 ns、输入 `-min 0 / -max 1 ns` 重新布局布线。仓库 RTL **未修改**。

审计确认了缺口构成：`act_addr` 896 个 IA BRAM 端点中 640 个失败（`act_addr[4..13]`，10 位 × 64）、`act_bank` 64 个全失败、`act_data` 1,024 个全失败、`act_we` 0 个失败，合计 **1,728**，与上一轮的归类一致。64 位 `act_data` 的最差 setup 为 3.556 ns，远超缺口 0.544，逐位初筛全部通过。

| 组 | 端点 | before hold 失败 | after hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: | ---: |
| **`act_data`** | 1,024 | **1,024** | **0** | −0.544 → **+0.056** | 3.556 → **0.848** |
| `act_addr` | 896 | 640 | **640** | −0.542（不变） | 1.610 → 1.176 |
| `act_bank` | 64 | 64 | **64** | −0.542（不变） | 3.322（不变） |
| `act_we` | 64 | 0 | 0 | +0.061 → +0.063 | 1.610 → 1.176 |

| 全局指标 | `0553cfa` | 本次 | 判定 |
| --- | ---: | ---: | --- |
| hold 失败 | 5,622 | **4,596** | ✅ −1,026 |
| THS | −2,325.267 | **−1,768.624** | ✅ +556.6 |
| WHS | −0.544 | **−0.542** | ≈ 不动 |
| WNS | −0.017 | **−0.015** | ≈ 不动 |
| setup 失败 | 1 | **2** | ❌ +1 |
| 布线 / 脉宽 | 107,705 全通 / 0 | 107,947 全通 / 0 | ✅ |
| LUT1 | 292 | **548**（275 + 17 + 256） | ✅ 精确闭合 |

`act_data` 的 hold 收益 0.600 ns、setup 代价 2.708 ns（约 1 : 4.5），与 scale 地址那次形状一致。**但全局 WHS 只动 0.002**，因为瓶颈立刻换成同模块的 `act_addr`（−0.542，0 逻辑级，纯走线 0.510 ns）：两组的缺口本来只差 0.002 ns。

按全量 4,596 条端点归类，**只有 IA BRAM 的 `act_data` 部分被消除**（1,728 → 704 = `act_addr` 640 + `act_bank` 64），其余原位：weight 流水 2,264（−0.489）、`rst` 等控制 732、scales 数据 448（−0.494）、`exp_q` 448（−0.415）。

上一轮的 scale 地址修复在本次**第二次独立重布线后仍为 0 失败**（`+0.065 / +0.081`，setup `0.655 / 0.756`），说明那 16 个 LUT1 不是一次性布局侥幸。

setup 的 2 个违例与本次改动无关：`u_mm_tile_frontend/remaining_q_reg[2]/C` → `g_lane[15]/[12].../u_mm_tile_ram_act/memory_reg_3/ENBWREN`，−0.015 / −0.012，8 级逻辑、route 占 77.7 %。这是 baseline 那条 WNS 限值路径的同一形状，三轮分别落在 `memory_reg_0/ENBWREN`（+0.005）、`g_weight_group[5].rd_row_q`（−0.017）、本次 `memory_reg_3/ENBWREN`（−0.015），**在 0 附近抖动 ±0.02**，属布局噪声。

结论：**全核仍未在 200 MHz 收敛**（hold 4,596、setup 2）。下一处可套用同一技巧的是 `act_addr`（setup 1.176 > 缺口 0.542）；`act_bank` 与地址组共享 −0.542 的最差形状，宜一并验证。[IA 写数据实验原始报告](evidence/soft16_ia_data_hold_46ad772/README.md)

### 正式 RTL 纳入四组写缓冲：IA hold 清零，setup 退化

`152a38c` 把此前验证过的两组缓冲（scale 写地址 16 个、IA 写数据 256 个）从临时副本移入 `v2/rtl`，并对每个四 K 条带组新增 11 个恒等 LUT1 缓冲 `{act_bank, act_addr[13:4]}`（4 × 11 = 44 个），总计 **316 个**。启用条件是 `route.tcl` 中新增的 `V2_BARE_L64_WRITE_BUFFERS` 宏，仅当「`--soft16` + 非寄存顶层 + 64 路」时定义，因此板级 `--soft16-plane`（WNS +0.146）不受影响；未定义时 `else` 分支退化为 `assign` 纯别名。`act_addr[3:0]` 仍直接参与 `wr_en` 选条带，未经缓冲。

用正常入口 `bash v2/scripts/run_route.sh --soft16-core build/soft16-core-152a38c 8 256 768 5.000` 布线，约束沿用 5 ns / 0.200 / `-min 0` / `-max 1`：

| 项 | `aa22f80` | **`152a38c`** | 判定 |
| --- | ---: | ---: | --- |
| **`act_addr[13:4]` + `act_bank` hold 失败** | **704** | **0** | ✅ 验收目标达成 |
| `act_data` / scale 写地址 hold 失败 | 0 / 0 | **0 / 0** | ✅ 保持 |
| IA BRAM 三组合计 | 1,728 | **0** | ✅ −1,728 |
| 全局 hold 失败 | 4,596 | **3,895** | ✅ −701 |
| THS | −1,768.624 | **−1,385.113** | ✅ +383.5 |
| WHS | −0.542 | **−0.494** | ✅ +0.048 |
| **WNS** | −0.015 | **−0.133** | ❌ **−0.118 退化** |
| setup 失败 / 布线 | 2 / 107,947 全通 | 2 / 107,992 全通 | 深度变差 |
| **LUT1** | 548 | **592** | 与预算 591 相符（275+16+256+44） |

全量 3,895 条端点归类（与 `summary.csv` 精确一致）只有 IA 三组被消除，其余原位：weight 流水 2,264（−0.489）、`rst` 等控制 735（−0.415）、scales RAM **数据/使能** 448（−0.494，`cfg_exp[0]` → `scales_reg…/RAMA/I`，不是写地址）、`exp_q` 448（−0.415）。**WHS 限值已转移到 `cfg_exp` 组**，该组在 `../soft16_cfg_timing_audit_37b37ed/` 已证明两侧见底，缓冲方案不适用。

**setup 退化不能归为布局噪声**：同形状路径四轮分别为 +0.005、−0.017、−0.015、**−0.133**，前三次跨度仅 0.022 ns，本次是其 6 倍。最差路径 `remaining_q_reg[5]` → `g_lane[14].../memory_reg_1/ENBWREN`（6 级，route 3.617 / 4.542 ns）中，单条 `read_a` 网（`FO=16`）占 **1.719 ns**，且路径含 phys_opt 的 `p_302_in_repN_alias`、`digit_q[23]_i_1_replica`——与「同模块新增 300 个 LUT1 → 局部拥塞上升 → 工具复制更多 net → 读通路被拉长」的方向一致。另有一条反向路径 `memory_reg_2/CLKBWRCLK` → `remaining_q_reg[4]/D`（−0.012），是新出现的形态。

结论：**704 个端点的验收目标达成，但全核仍未在 200 MHz 收敛**（hold 3,895、setup 2、WNS −0.133）。继续在该模块加缓冲会进一步挤压 `read_a`/`ENBWREN` 通路，需改用拥塞与布局手段。本版 RTL 已入库但尚未做功能回归。[正式布线原始报告](evidence/soft16_ia_addr_hold_152a38c/README.md)

### 窗口判据改造与 scale 写数据缓冲：setup 首次收敛

`b33f3bb` 一处修 setup、一处修 hold。setup 侧把「发射一次后窗口是否为空」从 16 位减法的 `remaining_q & (remaining_q - 1)` 改为四组并行判断：`can_replace` 现在等于「至少两个 quad 非空」∨「某个 quad 内有 ≥2 位置位」，与 `popcount ≤ 1` 等价（提交方已穷举 65,536 种掩码验证），从而让 BRAM 读使能绕开 CARRY4 进位链。hold 侧在裸核 L64 中每 8 路用 7 个恒等 `LUT1` 缓冲 `cfg_exp`（8 × 7 = **56 个**），**同拍转发到 `exp_q` 的路径按设计保留原网**。

| 项 | `152a38c` | **`b33f3bb`** | 判定 |
| --- | ---: | ---: | --- |
| **WNS / TNS / setup 失败** | −0.133 / −0.145 / **2** | **+0.041 / 0.000 / 0** | ✅ **setup 完全收敛** |
| **IA 读使能路径** | **−0.133** | **+0.263** | ✅ +0.396 |
| 该路径逻辑延迟 / 级数 | 0.925 ns / 6（CARRY4=2） | **0.438 ns / 5（无 CARRY4）** | ✅ 逻辑减半 |
| **hold 失败** | 3,895 | **3,419** | ✅ −476 |
| THS / WHS | −1,385.113 / −0.494 | **−1,166.270 / −0.489** | ✅ |
| 布线 / LUT1 | 107,992 全通 / 592 | 107,987 全通 / **646** | ✅ |

setup 的改善是**结构性的而非布局侥幸**：`Logic Levels` 中 CARRY4 彻底消失，逻辑延迟从 0.925 降到 0.438 ns（−53 %），上一轮那条 1.719 ns 的 `read_a` 网也随之消失；剩余 89.4 % 延迟都在走线。三组分类报告全部为正（internal +0.041、input +0.170、output +0.248），`routed_setup_endpoints.tsv` **只有表头**。

**hold 侧的关键分解**：`audit_bare_inputs.tcl` 的 `input_fanout.tsv` 显示 `cfg_exp` 896 个端点里只有 **448** 个失败，且最差终点是 `g_lane[30].exp_q_reg[6]/D` —— 是 `exp_q` 寄存器，不是 scale RAM。即 56 个缓冲成功清掉了 `cfg_exp → scale RAM 写数据` 那 448 个，而**同拍转发到 `exp_q`** 的另 448 个仍是失败（正是刻意保留的对照组，数量与最差值 −0.415 均未变）。这也解释了 WHS 只从 −0.494 改善到 −0.489。

全量 3,419 条端点归类（与 `summary.csv` 精确一致，求和 2,265+448+670+36 = 3,419）：weight 写流水 **2,265**（−0.489，最大且完全未处理，setup 裕量 **+3.5 以上**）、`exp_q` 转发 **448**（−0.415，setup +0.858）、`rst` 670（−0.382，终点 `out_row_reg[1]/D`，新形态）、`bank_q`/`k_last` 等 36。scales RAM 写数据 448 → **0**，写地址与 IA 三组保持 **0**。

结论：**setup 侧首次完全收敛**（WNS +0.041、0 失败端点），hold 从最初 7,719 降到 3,419（−56 %），但全核仍未在 200 MHz 收敛。下一目标顺序：weight 写流水 2,265（setup +3.5，余量最充足）→ `exp_q` 转发 448（setup +0.858 > 缺口 0.415）→ `rst` 670（需先做配对审计）。窗口判据属时序逻辑控制，功能回归尤其必做。[窗口/写数据实验原始报告](evidence/soft16_window_readdata_hold_b33f3bb/README.md)

### 权重组写入口总线缓冲：`weight_we` 清零，数据位未清

`504ddc7` 在裸核 L64 的 8 个权重组内，于原写寄存器之前对 `{weight_we, weight_bank, weight_addr, weight_data[128g +: 128]}` 各插 142 个恒等 `LUT1`，共 **1,136 个**（`WRITE_BITS = 1 + 1 + 12 + 128 = 142`）。写入时钟沿与 `if (write_enable)` 条件写结构均未改动。

| 项 | `b33f3bb` | **`504ddc7`** | 判定 |
| --- | ---: | ---: | --- |
| **WNS / TNS / setup 失败** | +0.041 / 0.000 / 0 | **+0.064 / 0.000 / 0** | ✅ 仍收敛且改善 |
| **hold 失败** | 3,419 | **2,281** | ✅ −1,138 |
| THS / WHS | −1,166.270 / −0.489 | **−838.925 / −0.489** | 限值换人 |
| LUT1 / Slice LUT | 646 / 58,808（13.58 %） | **1,782 / 59,959（13.84 %）** | +1,136 ✅ 全部进网表 |
| 布线 | 107,987 全通 / 0 | 108,014 全通 / 0 | ✅ |

**两项验收结论不同**。WNS 保住了（+0.041 → +0.064，`routed_setup_endpoints.tsv` 仍只有表头），但 `audit/input_fanout.tsv` 显示四类 `weight_*` 输入中**只有 `weight_we` 被清掉**：

| 端口组 | 端点 | hold 失败 | 最差 hold | 最差 setup |
| --- | ---: | ---: | ---: | ---: |
| **`weight_we`** | 1,136 | **1** | −0.414 | +0.639 |
| **`weight_data`** | 1,024 | **1,024** | −0.415 | +3.728 |
| **`weight_addr`** | 96 | **96** | −0.415 | +3.728 |
| **`weight_bank`** | 8 | **8** | −0.415 | +3.729 |

即占绝大多数的 1,128 个数据/地址/bank 端点**一个都没清**，只是最差值从 −0.489 改善到 −0.415（+0.074）。

**为什么一级缓冲不够**：对 `weight_data[101]` 实测 `LOGIC_LEVELS = 1`、`DATAPATH_DELAY = 0.546 ns`、`slack = −0.415 ns`（路径上只有本次插入的那一级 LUT）。结合 `cfg_exp` 同构路径的固定开销分解 `DCD 0.537 + uncertainty 0.235 + FDRE Hold_d 0.189 = 0.961 ns` 与 `arrival 0.546 ns`，单级 LUT1 只贡献 **0.074 ns**；要闭合 0.415 ns 需约 **5.6 级**串联，1,128 根 × 5–6 ≈ **5,600 个额外 LUT1**，不经济。

**尚未确定**：`weight_we`（1,136 → 1）与 `weight_data`（1,024 → 1,024）同属 `write_local` 的位、都只有 1 级逻辑，结果却完全不同。已确认的事实是**实测规律为「D 端全部失败、CE 端基本通过」**：`weight_we` 唯一残留的失败端点是 D 端（`g_weight_group[2].wr_en_q_reg/D`，−0.414），其余 1,135 个通过的都是 `data_q`/`wr_row_q` 的 CE 端；而 `weight_data` 的 1,024 个端点全部是 `data_q_reg[*]/D`，`weight_addr`/`weight_bank` 落在 `wr_row_q_reg[*]/D`，`cfg_exp` 落在 `exp_q_reg[*]/D`。D 端与 CE 端的差异来自保持时间要求还是走线长度，本轮未量化，**留作待查**。

全量 2,281 条端点归类（求和 1,130 + 667 + 448 + 36 = 2,281）：weight 写流水 **1,130**（−0.415）、`rst` 等控制 667（−0.415，`out_row_reg[1]/D`）、`exp_q` 转发 **448**（−0.415，对照保持）、`bank_q`/`k_last`/`plane_q` 36。**全局最差 hold 已离开权重组**，变为 `k_last[3] → last_lane_q_reg[3]/D` 的 **−0.489 ns**（0 逻辑级、纯走线 0.510 ns，仅 10 个端点）。

结论：**全核仍未在 200 MHz 收敛**（hold 2,281）。建议顺序：`k_last`（10 个、结构最简）→ `rst`（667 个）→ `exp_q` 转发（448 个，setup +1.122 余量充足）；`weight_data`/`addr`/`bank` 的 1,128 个建议先做 D 端/CE 端结构探针再决定。[权重组缓冲原始报告](evidence/soft16_weight_bus_hold_504ddc7/README.md)

### `cfg_exp` 转发缓冲：目标清零，MUX 另一条腿接管

`4f51f19` 在 `v2_row_drain.sv` 中为 8 个反量化 lane 块各加 7 个恒等 `LUT1`（`forward_exp`，共 **56 个**），只接到 `exp_q` 的同拍转发分支，`scales[read_group]` 与上一轮的 `scale_write_exp` 均未改动。

| 项 | `504ddc7` | **`4f51f19`** | 判定 |
| --- | ---: | ---: | --- |
| **`cfg_exp` hold 失败** | **448** | **0** | ✅ 验收目标达成 |
| `cfg_exp` 最差 hold / setup | −0.415 / +1.122 | **+0.056 / +1.305** | ✅ 两侧都改善 |
| scale 写地址 / 写数据 / IA 三组 | 0 / 0 / 0 | **0 / 0 / 0** | ✅ 全量端点计数为 0 |
| **WNS / TNS / setup 失败** | +0.064 / 0.000 / 0 | **+0.012 / 0.000 / 0** | ⚠️ 非负但退步 |
| **hold 失败** | 2,281 | **2,317** | ❌ +36 |
| **WHS** | −0.489 | **−0.415** | ✅ +0.074 |
| LUT1 / Slice LUT | 1,782 / 59,959 | **1,840 / 60,127（13.88 %）** | +58 |

三项验收全部满足（896 个 `cfg_exp` 端点归零、scale 写支路与 IA 三组保持 0、WNS 非负）。但**全局 hold 反而 +36**，原因是同一个 `exp_q` 三路选择的**控制腿**接管了违例：

```systemverilog
if (load_scale)
    exp_q <= (write_lane && cfg_group == read_group) ? forward_exp[lane/8] : scales[read_group];
```

`load_scale` / `write_lane` / `cfg_group` 全部由 `cfg_col` 派生，缓冲数据腿后 `cfg_col[3]` 立即成为新最差起点。**`exp_q` 组数量仍是 448**（同一批 `exp_q_reg[*]/D`），但源端口从 `cfg_exp[5]` 变成 `cfg_col[3]`；全量端点中 `cfg_exp` 计数已为 0。

全量 2,317 条归类（求和 1,129 + 704 + 448 + 36 = 2,317）：weight 写流水 1,129（−0.415）、`rst` 等控制 **704**（−0.414，落点变为 `u_pe_array/valid_q_reg[*]/R`）、`exp_q` 448（改由 `cfg_col[3]` 驱动）、`bank_q`/`k_last`/`plane_q` 36。上一轮的 `k_last[3]` −0.489 已消失，**WHS 改善到 −0.415，是历史最好**。`ia_read_setup.rpt` 也从 +0.263 继续改善到 **+0.531**。

**新增 `audit_weight_we.tcl` 的八组对照回答了上一轮遗留问题**：hold 与最短数据路径严格负相关。8 组按 `min data delay` 排（2.013 → 0.546 ns）与按 hold 排（+1.456 → −0.414 ns）几乎一致；唯一失败的 group 2 走线仅 0.546 ns（低于固定开销 0.961），最好的 group 1 走线 2.013 ns。即违例**纯属物理距离**，与 `bel` 类型无关；要修 group 2 需补约 0.415 ns，按单级 LUT1 贡献 0.074 ns 需 **5–6 级**，与上轮估算一致，且 group 1 的 setup 已降到 +0.837，加延迟须同步盯 setup。

结论：**全核仍未在 200 MHz 收敛**（hold 2,317）。建议顺序：`rst`（704 个，需先做配对审计）→ `cfg_col` 控制腿（448 个，setup 余量仅 +0.709 需重测）→ `weight_we` group 2（5–6 级）。`weight_data`/`addr`/`bank` 的 1,128 个暂缓。[转发缓冲原始报告](evidence/soft16_exp_forward_hold_4f51f19/README.md)

### L64 转发选择位缓冲：`exp_q` 归零，WNS 扩大十倍

`ee61630` 在 `v2_row_drain.sv` 中为 8 个 lane 块各加 2 个恒等 `LUT1`（`forward_lane` 的 bit 1/bit 2，共 **16 个**），把 `cfg_col[3]`/`cfg_col[4]` 从同拍 `exp_q` 转发选择中隔离出来。新增 `forward_hit` 与原 `write_lane && cfg_group == read_group` 语义等价（三项条件一致，仅 lane 比较改走缓冲网），而 `write_lane` 本身**完全未改**，scale RAM 写入沿用原译码。同时 `audit_bare_inputs.tcl` 把端口范围扩到含 `rst`/`cfg_col`，并把 `-max_paths` 由「≥16384 报错」改为自适应翻倍。

| 项 | `4f51f19` | **`ee61630`** | 判定 |
| --- | ---: | ---: | --- |
| **`exp_q_reg[*]/D` hold 失败** | **448** | **0** | ✅ 验收目标达成 |
| **`cfg_col` 全扇出 hold 失败** | — | **0**（11,776 端点） | ✅ |
| `cfg_exp` / scale 写地址 / 写数据 / IA 三组 | 0 / 0 / 0 / 0 | **0 / 0 / 0 / 0** | ✅ 保持 |
| **WNS / TNS / setup 失败** | +0.012 / 0.000 / 0 | **+0.120 / 0.000 / 0** | ✅ 余量扩大十倍 |
| **hold 失败** | 2,317 | **1,899** | ✅ −418 |
| THS | −848.592 | **−687.589** | ✅ +161 |
| **WHS** | **−0.415** | **−0.489** | ❌ −0.074（限值换人） |
| LUT1 / Slice LUT | 1,840 / 60,127 | **1,855 / 60,091（13.87 %）** | +15 |

`cfg_col` 的 11,776 个端点现全部通过 hold（最差 +0.056，setup 仍余 **+0.595**），
上一轮作为这 448 个唯一源头的 `cfg_col[3]` 已完全从失败清单消失（全量端点中
`exp_q_reg`、`cfg_col`、`cfg_exp` 三类源端计数均为 0）。

全量 1,899 条归类（求和 1,129 + 732 + 38 = 1,899）：weight 写流水 1,129（−0.415）、
`rst`/`out_ready` 等 **732**（−0.380）、`k_last`/`compute_bank` 等 **38**。**`exp_q` 的 448 已消除**。

**WHS 退步的原因**：`k_last[0..9]` 这 10 个端点重新失败（`k_last[4]` → `last_window_q_reg[0]/D`，
−0.489），与 `504ddc7` 那轮的全局限值相同。它位于 `mm_tile_frontend`，与本轮只改
`v2_row_drain` 无交集，属布局与竞争的产物。

**审计扩展暴露的新事实**：`rst` 有 4,100 个端点、731 个 hold 失败（最差 −0.380），
而它的**最差 setup 仅 +0.120** —— 正是本轮全核 WNS 的来源。即 `rst` 同时持有 hold 违例与
setup 限值，余量很薄，后续若给它加缓冲必须先做配对审计。

结论：**全核仍未在 200 MHz 收敛**（hold 1,899）。下一击应是 `k_last`（10 个端点、0 逻辑级、
最划算）；`rst`（4,100 端点）数量最大但 setup 只剩 +0.120，需先审计。本轮同时改善
hold 与 setup，是罕见的双赢。[转发选择位缓冲原始报告](evidence/soft16_lane_select_hold_ee61630/README.md)

### PE cluster 复位局部化：`rst` 减 614，`k_last` 只买到一级

`29c6b2a` 新增 54 个恒等 LUT1：`v2_pe_array.sv` 中每个行对（`P/2 = 4` 组）为
`RESET_BLOCKS = (C+23)/24 = 11` 个列块各加 1 个，共 **44 个**，让 8 个相邻三列 pack 共享
一条局部复位支路（`cluster_reset[col_base/24]`）；`mm_tile_frontend.sv` 中为
`K_AW = clog2(768) = 10` 位 `k_last` 各加 1 个（`capture_k_last`），共 **10 个**。
IA BRAM 复位保持原支路。同时 `audit_bare_inputs.tcl` 把 `k_last` 纳入逐端点审计。

| 项 | `ee61630` | **`29c6b2a`** | 判定 |
| --- | ---: | ---: | --- |
| **`rst → PE cluster` hold 失败** | 731（`rst` 合计） | **117**（cluster 剩 5） | ✅ **−614** |
| **`clear_e5`/`valid_e5` 端点清零** | — | **683 / 688（99.3 %）** | ✅ |
| **`k_last` 的 10 个端点** | 10 失败，最差 −0.489 | **10 失败，最差 −0.415** | ❌ 未清零 |
| **WNS** | +0.120 | **+0.185** | ✅ +0.065 |
| setup_internal / input / output | +0.131 / +0.120 / +0.351 | **+0.185 / +0.403 / +0.311** | ✅ 全 MET |
| **hold 失败** | 1,899 | **1,284** | ✅ −615 |
| WHS / THS | −0.489 / −687.589 | **−0.415 / −500.415** | ✅ |
| **`rst` 最差 setup** | **+0.120**（= 全核 WNS） | **+0.403** | ✅ 上轮担忧解除 |
| LUT1 / Slice LUT | 1,855 / 60,091 | **1,956 / 60,374（13.94 %）** | +101 / +283 |
| 布线 | 108,230 全通 / 0 | **108,402 全通 / 0** | ✅ |

**`rst` 是明确成功**：688 个 `clear_e5`/`valid_e5` 端点中 683 个清零。残留 5 个
（`clear_e5_reg/D`，最差 −0.414）是单个 LUT1 驱动 16 个负载被摆远造成的扇出问题，非深度不足。
剩余 112 个 `rst` 失败**全部落在未缓冲分支**（102 个 `R` 引脚如 `compute_done_reg/R`、
`FSM_sequential_core_cs_reg/R`、`rd_ptr_q_reg[*]_rep_replica_*/R`，最差 −0.321），本轮未覆盖。

**`k_last` 是明确不够**：最差从 −0.489 变 −0.415，差值 **0.074 ns 恰好等于一级 LUT1 的
hold 贡献**，即 10 个缓冲确实生效但只买到一级。清零需 $\lceil 0.415/0.074 \rceil = 6$ 级级联、
约 60 个 LUT1；其 setup 余量 +3.728，加级数无风险。

**LUT1 普查解释了 +101 而非 +54**：逐实例导出 1,956 条并与上轮 DCP 同口径对比，得
`u_reset_buffer` 44、`u_last_buffer` 10（与推导逐字吻合），另有 **`valid_e5_i_1*` 44 个**
是综合器为反相支路补的 LUT1 —— 因 `valid_e5 <= !rst && valid_e4` 需要反相，而中间插入
`cluster_reset` 后该网不能再被反相复用。若要压缩，可让 `u_reset_buffer` 正反双相输出。

**功能回归（拖欠九轮）已补齐**：VCS 8 个用例全 PASS —— `bg50-smoke` 与
`phasep-smoke-jds1x1pf` 回放（L64，dense+skip）、directed（L64 与 L32，K=768，5 tile，
dense+skip）。同时验证了此前累积未回归的 `multiple_set4` 窗口判据重写、`forward_hit`、
`forward_exp`、`forward_lane`、`scale_write_exp/address`、`ia_write_data/row` 与
1,136 个 weight-bus LUT1。

结论：**全核仍未在 200 MHz 收敛**（hold 1,284，WHS −0.415）。setup 三类全为正，可继续加级数。
下一轮对 `k_last` 应一次加 **6 级级联**（约 60 个 LUT1），不要再来一轮 1 级；
`rst` 顶层缓冲（112 个）现在有 +0.403 的 setup 余量可吃；`weight_data/addr/bank` 的 1,128 个
仍不经济。[复位与 K 上限缓冲原始报告](evidence/soft16_klimit_reset_hold_29c6b2a/README.md)
### 六级恒等延迟：`k_last` 清零，W4 单通道对照量化斜率

`58f0806` 在 `mm_tile_frontend.sv` 末尾新增 `mm_tile_input_delay` 模块（6 级
`LUT1 #(.INIT(2'b10))`，每级 `DONT_TOUCH`），把裸核 L64 的 `k_last[9:0]`
（`K_AW = clog2(768) = 10` 位）从 1 级改为 6 级，共 **60 个 LUT1**；同时把
`weight_data[3:0]`（`g == 0` 通道 0 的四位 W4）也改为 6 级（**24 个 LUT1**），
同组 `weight_data[7:4]` **保留 1 级作对照**。合计 +70 个 LUT1。

| 项 | `29c6b2a` | **`58f0806`** | 判定 |
| --- | ---: | ---: | --- |
| **`k_last` 的 10 个端点** | 10 失败，最差 −0.415 | **0 失败**（+0.318 … +0.700） | ✅ **全部清零** |
| **`weight_data[3:0]`（6 级）** | −0.415 | **+0.261 … +0.700**，均值 **+0.475** | ✅ 实验组 |
| **`weight_data[7:4]`（1 级对照）** | −0.380 | **−0.380 / −0.379 / −0.380 / −0.380** | ❌ 对照组 |
| **两组净差** | — | **hold +0.855 ns，setup 1.472 ns** | ✅ 斜率量化 |
| **WNS** | +0.185 | **+0.208** | ✅ +0.023 |
| setup_internal / input / output | +0.185 / +0.403 / +0.311 | **+0.208 / +0.277 / +0.224** | ✅ 全 MET |
| **hold 失败** | 1,284 | **1,261** | ✅ −23 |
| **WHS / THS** | −0.415 / −500.415 | **−0.456 / −494.083** | ❌ −0.041 / ✅ +6.3 |
| **LUT1** | 1,956 | **2,026** | ✅ **+70，与预测精确一致** |
| Slice LUT | 60,374（13.94 %） | 60,433（13.95 %） | +59 |

**`k_last` 10/10 清零**：hold 从 −0.415 变成 **+0.318 … +0.700**，平均收益 **+0.856**；
setup 从 +3.728～3.760 降到 **+1.827 … +2.563**，最少仍余 +1.827。折合每级
**0.143 ns**，比上一轮单级实测的 0.074 ns 高 —— 名义估算过于保守。

**W4 单通道对照是本轮最强证据**：同通道、同 `data_q_reg` 组，唯一差别是级数。
6 级组均值 **+0.475**，1 级组均值 **−0.380**，净差 **+0.855 ns** ——
与 `k_last` 独立测得的 **+0.856 ns** 几乎完全一致，说明斜率在两个不同寄存器组上
可复现，不是布局偶然。setup 代价为 1.472 ns（3.729 → 2.257），占原有的 39 %；
`weight_data` 原 setup 余量极充裕，推广无 setup 风险。

**WHS 退到 −0.456 的原因**：`digit_plane` 组在 `plane_q_reg` 上重新洗牌，
`plane_q_reg[0..1]_rep/D` 从 −0.370/−0.397 一起恶化到 −0.456，而同组 `[0]/D` 反而
从 −0.397 微升到 −0.394。起点 `digit_plane`、终点 `plane_q_reg`，本轮均未触碰，
属布局竞争。同时 `weight_we` 的 `g_weight_group[3].wr_en_q_reg/D` 新增 1 条 −0.414，
同样走未改动的 `u_write_buffer` 支路。

**LUT1 普查确认无折叠**：独立会话导出 2,026 条实例路径，`g_last_bit` 下精确 **60** 个、
`g_first_channel` 下精确 **24** 个、1 级 `u_write_buffer` 从 1,136 减到 **1,132**
（正好少 4 位），`u_reset_buffer` 仍 **44**。60 和 24 都是「级数 × 位数」的精确值，
排除了「延迟链被优化掉、收益来自布局巧合」的可能。

**功能回归 12/12 PASS**：`bg50-smoke` 与 `phasep-smoke-jds1x1pf` 回放、directed
（K=768，5 tile），L64 与 L32 各跑 dense+skip。`overlapping_writes` 与上一轮
**逐位相同**（2,262 / 1,932 / 2,226 / 1,838）—— 纯组合延迟只推迟到达时刻、不改逻辑值，
功能正确性由此确证。

结论：**全核仍未在 200 MHz 收敛**（hold 1,261，WHS −0.456）。但方法已完全量化：
**6 级 = +0.856 ns hold，代价 1.472 ns setup，资源 6 LUT1/位**。
下一步优先 `digit_plane` 6 级（仅 12 个 LUT1，清掉当前全局限值），
再把 `weight_data` 全 128 位 × 8 组改 6 级（6,144 个 LUT1，可清 1,020 个违例），
其后 `weight_addr` + `weight_bank`（624 个）与 `rst` 顶层树。
当前 Slice LUT 仅 13.95 %，6,768 个 LUT1 只占 1.56 个百分点，资源完全够。
[六级延迟原始报告](evidence/soft16_six_stage_delay_58f0806/README.md)

### 六级延迟推广到全 W4 载荷：hold 237，单轮降 81 %

`29d7041` 把 6 级恒等延迟从四位对照推广到**全部 1,024 位权重载荷**
（`g_write_bit` 的 `if (b < WIDTH)` 分支），并为 `digit_plane` 的两位捕获输入
新增同样结构（`capture_plane`），地址/bank/写使能继续走单级 `else g_single` 支路。
`audit_bare_inputs.tcl` 把 `digit_plane` 纳入逐端点审计。

| 项 | `58f0806` | **`29d7041`** | 判定 |
| --- | ---: | ---: | --- |
| **`weight_data` hold 失败** | **1,020** | **0** | ✅ 全部清零 |
| **`digit_plane` hold 失败** | **6** | **0** | ✅ 全部清零 |
| **全核 hold 失败** | 1,261 | **237** | ✅ **−1,024（−81 %）** |
| **THS** | −494.083 | **−84.293** | ✅ −410（降 83 %） |
| WHS | −0.456 | **−0.415** | ✅ +0.041 |
| **WNS** | +0.208 | **+0.114** | ✅ 非负（−0.094 代价） |
| setup_internal / input / output | +0.208 / +0.277 / +0.224 | **+0.114 / +0.157 / +0.156** | ✅ 全 MET |
| **LUT1** | 2,026 | **7,142** | +5,116（预测 +5,112） |
| Slice LUT | 60,433（13.95 %） | **64,948（14.99 %）** | +4,515 |
| 布线 / 路由错误 | 108,475 全通 | **113,558 全通 / 0** | ✅ |
| DRC | 1,022（全 Warning） | **1,022（完全相同）** | ✅ 无新增 |

**`weight_data` 全 1,024 位清零**：hold 最差从 −0.415 变为 **+0.155**，setup 均值从
3.728 降到 **2.256**，最差仍余 **+1.172**。setup 代价 1.472 ns 与上轮四位对照实测的
1.472 ns **完全一致**；且本轮全宽 setup 均值 **2.256** 与上轮四位组的 **2.257**
几乎相同，说明推广 256 倍范围后性质完全稳定。

**`digit_plane` 6 条全部转正**：仅 12 个 LUT1，最差从 −0.456 变成 **+0.316**。
两个 `_rep` 副本受益最大（+0.77 ~ +0.93），因为它们负载最重、原本持有全局限值。

**LUT1 普查定位到 +4**：`g_write_data` 精确 **6,144** = 1024 × 6（无折叠无复制）、
`g_write_bit` 从 1,132 减到 **112**（正好少 1,020）、`g_last_bit` 不变 **60**、
`g_plane_bit` 是 **16** 而非 12 —— 多出的 4 个是综合器把最后一级复制两次以驱动
`plane_q` 的三个寄存器副本（`plane_q_reg[0]`、`_rep`、`_rep__0`）。这是有益的自动
优化，正是它让 `_rep` 副本得以清零。

**DRC 无退化**：1,022 条全部为 Warning/Advisory（`CFGBVS-1` 1、`DPIP-1` 680、
`RTSTAT-10` 1、`AVAL-4` 340），与 `58f0806`、`29c6b2a`、`ee61630` 三轮**逐项相同**，
说明 5,116 个新增 LUT1 未引入任何新问题。

**功能回归 12/12 PASS**：`overlapping_writes` 与上两轮**逐位相同**
（2,262 / 1,932 / 2,226 / 1,838）。本轮替换的是**功能数据**（W4 权重载荷）而非控制信号，
计数不变证明延迟不改变逻辑值。

结论：**全核仍未在 200 MHz 收敛**（hold 237，WHS −0.415）。本轮是收敛进程里
**单轮降幅最大的一次（−1,024，−81 %）**，THS 从 −494 降到 −84。
剩余三大块：`weight_addr` 96 + `weight_bank` 8 = **104 位**（与 `weight_data` 同一
生成器，只差 `b >= WIDTH` 分支，**520 个 LUT1** 可清）、`rst` **110** 条（需顶层树，
但 `rst` 最差 setup 已降到 +0.157）、`compute_bank` 等杂项 **25** 条。
[全宽推广原始报告](evidence/soft16_w4_payload_delay_29d7041/README.md)

### 权重坐标缓冲与 drain 复位拆分：hold 46，setup 反升

`174a9cd` 处理剩余 237 条中最大的两组。`mm_tile_frontend.sv` 把 `g_write_bit` 的
`else if (b < WRITE_BITS-1)` 分支（12 位地址 + 1 位 bank，共 **13 位** × 8 组）
也改为 6 级，只把高扇出的 `weight_we`（`b == 141`）保留 1 级；`mm_tile_input_delay`
参数化为 `#(parameter integer STAGES = 6)`。`v2_row_drain.sv` 把 `rst` 拆成
`control_rst`（**4 级**，驱动 `reserving_q`/`offer_q`/`room_q` 等调度游标）与
`pointer_rst`（**6 级**，驱动 `wr_ptr_q`/`rd_ptr_q`），IA BRAM 复位仍走原始 `rst`。
审计脚本新增 `compute`、`compute_bank*`、`skip_enable`、`out_ready`，
并为 `compute_bank*` 的空路径加豁免。

| 项 | `29d7041` | **`174a9cd`** | 判定 |
| --- | ---: | ---: | --- |
| **`weight_addr` hold 失败** | **96** | **0** | ✅ 全部清零 |
| **`weight_bank` hold 失败** | **8** | **0** | ✅ 全部清零 |
| **`rst` hold 失败** | **110** | **25** | ✅ −85（降 77 %） |
| **全核 hold 失败** | 237 | **46** | ✅ **−191（−81 %）** |
| **THS** | −84.293 | **−16.353** | ✅ −68（降 81 %） |
| WHS | −0.415 | **−0.415** | 持平（限值转给 `compute_bank`） |
| **WNS** | +0.114 | **+0.165** | ✅ **+0.051（改善）** |
| setup_internal / input / output | +0.114 / +0.157 / +0.156 | **+0.165 / +0.289 / +0.181** | ✅ 三类全升 |
| **LUT1** | 7,142 | **7,666** | +524（预测 +530） |
| Slice LUT | 64,948（14.99 %） | **65,338（15.08 %）** | +390 |
| 布线 / 路由错误 | 113,558 全通 | **113,961 全通 / 0** | ✅ |
| DRC | 1,022（全 Warning） | **1,022（完全相同）** | ✅ 无新增 |

**`weight_addr` 96 + `weight_bank` 8 全部清零**：hold 最差从 −0.415 变为
**+0.186 / +0.370**，setup 从 3.728 降到 **+1.669 / +1.238**。`weight_we` 按设计
保留 1 级，仍零失败（+0.058）。

**`rst` 110 → 25**：`g_row_drain` 相关的 94 条中只剩 **2 条**仍失败
（`drain_done_reg/D` 与 `read_valid_q_reg/D`，均 −0.380）。`rst` 最差 setup 从
+0.157 改善到 **+0.289**。剩余 25 条分两类：**19 个异步复位端（`R` 引脚）**
如 `compute_done_reg/R`、`FSM_sequential_core_cs_reg/R`、`u_v2_pe_array/valid_q_reg[0..4]/R`、
`u_dequant/valid_q_reg[0..3]/R`，它们**仍走原始 `rst` 支路**、本轮未覆盖；
以及 **6 个 `D` 引脚**（`partial_pending_reg/D` 与 `compute` 共享驱动，
4 个 `clear_e5_reg/D` 是 cluster 残留）。

**setup 三类全部改善**（internal +0.051、input +0.132、output +0.025），这是本轮最
反直觉的结果：新增 524 个 LUT1 反而让 WNS 从 +0.114 升到 **+0.165**。原因是 6 级链把
原本集中在 `g_w_pipeline` 输入侧的压力重新分配，缓解了内部路径竞争。0 个 setup 失败端点。

**drain 复位拆分的语义风险已验证**：`control_rst`（4 级）与 `pointer_rst`（6 级）
延迟不同，复位释放时刻错开约 2 级 LUT 延迟。因为是同步复位，两者都在同一条
`posedge clk` 上升沿生效；12 个 VCS 用例全 PASS 且 `overlapping_writes` 逐位不变
（2,262 / 1,932 / 2,226 / 1,838），证明调度游标与 FIFO 指针没有失配。

**LUT1 对账**：`g_write_row` 精确 **624** = 13 × 8 × 6（104 个顶替原有单级，净增 520）、
`g_single` 从 112 减到 **8**（正好剩 `weight_we`）、`u_control_reset` **4**、
`u_pointer_reset` **6**。实测总增 **+524**，与预测 +530 差 6，差额为 `valid_e5`
反相器（−4）与残余综合产物（−2），与本轮改动无关。

结论：**全核仍未在 200 MHz 收敛**（hold 46，WHS −0.415）。距清零只剩四个小分支：
**`compute_bank`**（19 条，全局限值 −0.415，但 `PAIR_W = 23` 位单端口，仅需约 138 个
LUT1，setup 余量 +0.849，且 `[2][3][5][22]` 四位已通过）、**`rst` 的 19 个 `R` 引脚**
（需单独缓冲分支，setup 余量 +0.289）、**`rst` 的 6 个 `D`** 与
**`skip_enable`/`compute`** 各 1 条。
[坐标与复位拆分原始报告](evidence/soft16_waddr_reset_split_174a9cd/README.md)

### 命令捕获缓冲与同步复位分支隔离：hold 8，只差两个根因

`0b9addb` 处理剩余 46 条中的四组。`mm_tile_frontend.sv` 为 `run_bank`（`PAIR_W = 23` 位
全端口）和 `skip_enable` 各加 6 级（`capture_bank` / `capture_skip`），**IA 首次读仍用
`run_bank` 直连**以保留首读地址预算；`v2_gemm_core.sv` 把 `partial_pending` 改写为
`pending_compute ^ drain` 并给 `compute` 加 6 级、给状态机加 `state_rst` 6 级；
`v2_pe_array.sv` 加 `valid_rst`、`v2_row_drain.sv` 加 `converter_rst`（反量化流水线）；
`mm_tile_frontend.sv` 拆成两个 `always` 块，`valid_rst`（6 级）管五个有效/完成寄存器、
`rst`（直连）管命令捕获与窗口状态；`read_valid_q` 去掉 `!rst`（复位由 `control_rst` 分支处理）。

| 项 | `174a9cd` | **`0b9addb`** | 判定 |
| --- | ---: | ---: | --- |
| **`compute_bank` hold 失败** | **19** | **0** | ✅ 全部清零 |
| **`compute` hold 失败** | **1** | **0** | ✅ 全部清零 |
| **`skip_enable` hold 失败** | **1** | **0** | ✅ 全部清零 |
| **`rst` hold 失败** | **25** | **7** | ✅ −18（降 72 %） |
| **全核 hold 失败** | 46 | **8** | ✅ **−38（−83 %）** |
| **THS** | −16.353 | **−3.108** | ✅ −13（降 81 %） |
| WHS | −0.415 | **−0.414** | 持平 |
| **WNS** | +0.165 | **+0.153** | ✅ 非负 |
| setup_internal / input / output | +0.165 / +0.289 / +0.181 | **+0.158 / +0.190 / +0.153** | ✅ 全 MET |
| **LUT1** | 7,666 | **7,847** | +181（预测 +174） |
| Slice LUT | 65,338（15.08 %） | **65,508（15.12 %）** | +170 |
| 布线 / 路由错误 | 113,961 全通 | **114,312 全通 / 0** | ✅ |
| DRC | 1,022（全 Warning） | **1,022（完全相同）** | ✅ 无新增 |

**四组清零**：`compute_bank` 全 3,607 个端点通过，最差 hold **+0.050**（余量仅 50 ps），
setup 从 +3.728 降到 **+0.708**；`compute`、`skip_enable`、`out_ready` 均零失败。

**`rst` 25 → 7，19 个 `R` 引脚全部清零** —— 四条新复位分支（`state_rst` /
`valid_rst`×2 / `converter_rst`）精确对应上轮的 `compute_done_reg/R`、
`FSM_sequential_core_cs_reg/R`、`valid_q_reg[0..4]/R`、`u_dequant/valid_q_reg[0..3]/R` 等。

**剩余 8 条只有两个根因**：

**类型 A（7 条）：`rst → clear_e5_reg/D`，扇出问题而非深度不足。** 新增的
`reset_buffer_fanout.tsv` 探针记录了 44 个 `u_reset_buffer` 的实际负载数：
**12 个驱 14 负载**、28 个驱 10、4 个驱 8。7 条失败全部落在扇出 14 的那 12 个上
（pack 177→block 7、66→block 2、246→block 10、87→block 3）。解法是拆分扇出，约 +22 LUT1。

**类型 B（1 条）：`drain → partial_pending_reg/D`，典型两腿打地鼠。**
`partial_pending_reg/D` 有三条腿，实测 `rst` **+0.784**、`compute` **+0.583**（均安全），
唯 `drain` 腿 **−0.380**。`compute` 腿被 6 级链推安全后，违例立刻交给未缓冲的 `drain` 腿
—— 与 `ee61630` 的 `exp_q` MUX 同一模式。

**⚠️ 审计覆盖缺口**：`drain` **不在 `audit_bare_inputs.tcl` 的端口集内**，
`input_fanout.tsv` 的 `drain` 端点计数为 **0**，因此该腿完全不可见，
只有 `hold_endpoints.tsv` 的全量导出能反映。下一轮处理 `drain` 前必须先把
`drain` 加入 `foreach pattern` 列表。

**LUT1 对账**：`g_bank_capture` 精确 **138** = 23 × 6（`PAIR_W` 全端口）、
`u_skip_capture` 6、`u_valid_reset` 12（两处）、`u_state_reset` 6、
`u_pending_compute` 6、`u_converter_reset` 6 —— 新增六项合计 **174**，
总增量 181 的差额 +7 为 `g_plane_bit` 的 +2（复制差异）与残余综合产物 +5。

**功能回归 12/12 PASS**，`overlapping_writes` 连续五轮逐位相同
（2,262 / 1,932 / 2,226 / 1,838）。本轮改动最深 —— `partial_pending` 改写为 XOR 逻辑、
`read_valid_q` 去掉复位条件、frontend 拆成两个 `always` 块、四条复位支路错开释放 ——
全部通过回归验证等价性。

结论：**全核仍未在 200 MHz 收敛**（hold 8，WHS −0.414），但**只差两个根因**：
把 `drain` 加入审计端口集并加 6 级（**6 个 LUT1**，清 1 条）、拆分 `u_reset_buffer`
扇出（**约 +22 LUT1**，清 7 条）。**合计约 28 个 LUT1 即可清零全部 8 条**，
届时 setup 已 0 失败、三类全正（+0.153 / +0.190 / +0.158），WHS 转正即可宣称时序闭合。
[命令捕获与复位隔离原始报告](evidence/soft16_cmd_capture_reset_0b9addb/README.md)

### 逐实例 pad 的边界：`drain` 清零，`clear_e5` 失败点精确平移

`96fcc9f` 处理剩余 8 条。`v2_gemm_core.sv` 给 `drain` 加 6 级（`pending_drain`，
与已有的 `pending_compute` 对称），并把 `drain` 纳入 `audit_bare_inputs.tcl` 端口集；
`v2_pe_cluster.sv` 新增 `PAD_CLEAR` 参数，为选中的 cluster 在 `clear_e5` 清零输入
补 5 级（`valid_e5` 仍用原始 `rst`）；`v2_pe_array.sv` 用硬编码的 7 个
`(pair_index, col_base)` 组合打开该参数。

| 项 | `0b9addb` | **`96fcc9f`** | 判定 |
| --- | ---: | ---: | --- |
| **`drain` hold 失败** | 未审计 | **0 / 1,164** | ✅ 纳入审计并全部通过 |
| `partial_pending_reg` 三条腿 | `drain` −0.380 | **+0.784 / +0.583 / +0.083** | ✅ 全安全 |
| **被 pad 的 7 个 `clear_e5`** | −0.414 ~ −0.379 | **+0.584 ~ +1.030** | ✅ pad 生效 |
| **`clear_e5` 失败数** | 7 | **7**（位置全换） | ❌ 未减少 |
| **两轮失败集合交集** | — | **∅（空集）** | ⚠️ 方法失效 |
| **全核 hold 失败** | 8 | **7** | 仅 −1 |
| WHS / THS | −0.414 / −3.108 | **−0.415 / −2.833** | 持平 / +0.275 |
| **WNS** | +0.153 | **+0.053** | ⚠️ 余量掉到 1/3 |
| setup_internal / input / output | +0.158 / +0.190 / +0.153 | **+0.053 / +0.191 / +0.092** | ⚠️ internal 与 output 变薄 |
| **LUT1** | 7,847 | **7,886** | +39（预测 +41） |
| Slice LUT | 65,508（15.12 %） | **65,656（15.16 %）** | +148 |
| 布线 / 路由错误 | 114,312 全通 | **114,278 全通 / 0** | ✅ |
| DRC | 1,022 | **1,022（完全相同）** | ✅ 无新增 |

**`drain` 一半完全达成**：1,164 个端点全部通过（最差 +0.083），
`partial_pending_reg/D` 的三条腿（`rst` +0.784、`compute` +0.583、`drain` +0.083）
现已全部安全，两腿都缓冲后 XOR 语义仍正确（回归验证）。

**`clear_e5` 一半是方法层面的证伪，不是简单未完成。** 7 个被 pad 的实例确实全部转正
（+0.584 ~ +1.030），但**换成 7 个完全不同的实例失败**：

| | 位置集合 |
| --- | --- |
| `0b9addb` 失败 | `{0·177, 2·66, 0·246, 1·87, 3·87, 1·246, 2·87}` |
| `96fcc9f` 失败 | `{0·249, 1·117, 0·117, 0·162, 1·192, 3·192, 3·48}` |
| **交集** | **∅** |

新失败点的 setup 余量（3.729~3.760）与旧失败点（3.728~3.760）**几乎相同**，
说明 `clear_e5` 的 88 个汇集中在同一临界带上，**哪 7 个最差由布局竞争决定**。
因此「逐实例挑点 → pad → 重跑」这个循环不会收敛：抬升 7 个，剩下 81 个里最低的
7 个立刻顶上来。问题在**共享的 `cluster_reset` 分支深度**，不在个别实例。

**WNS 从 +0.153 掉到 +0.053**（internal +0.158 → +0.053、output +0.153 → +0.092），
35 个新 LUT1 加剧了 `v2_pe_array` 内的局部竞争。setup 仍 0 失败、三类全正，
但 internal 只剩 53 ps —— 继续加缓冲的空间在收窄。

**LUT1 对账**：`g_pad_clear` 精确 **35**（7 × 5）、`g_direct_clear` **0**（`assign` 直连）、
`u_pending_drain` **6**，合计 41，实测总增 +39（差 −2 为残余综合产物）。
`u_pending_compute` 6、`g_bank_capture` 138、`u_reset_buffer` 44 均未变。

**功能回归 12/12 PASS**，`overlapping_writes` 连续六轮逐位相同
（2,262 / 1,932 / 2,226 / 1,838）。

结论：**全核仍未在 200 MHz 收敛**（hold 7，WHS −0.415）。十三组已零失败，
只剩 `rst` 一组 7 条，且已证明逐实例 pad 无效。从本批数据可推出两条替代：
把共享的 `cluster_reset` 从 1 级提到 **4 级**（44 个 buffer 各 +3 = **132 个 LUT1**），
让全部 88 个汇共享 +0.57 ns，应可一次全清；或去掉白名单做**全量 pad**
（88 × 5 = 440 个 LUT1）。**推荐前者** —— 同一处结构改动、对所有实例同时生效、
成本只有全量 pad 的 30 %。需注意 setup internal 余量已降到 +0.053，加缓冲时
要同步关注 internal 路径。
[逐实例 pad 原始报告](evidence/soft16_cluster_pad_96fcc9f/README.md)

### 分组清零支路：`clear_e5` 344/344 清零，`valid_e5` 接手

`3e4609e` 移除硬编码的 7 个 `(pair_index, col_base)` 白名单，改为**每组独立 4 级清零支路**：
`v2_pe_array.sv` 在每个 `g_reset_block`（共 44 个，覆盖 344 个 cluster）内新增
`mm_tile_input_delay #(.STAGES(4)) u_clear_reset`，输出 `cluster_clear[rb] = clear_rst || acc_clear`
接到 cluster 的 `acc_clear` 端口；`v2_pe_cluster.sv` 用新参数
`ACC_CLEAR_INCLUDES_RST(1'b1)` 把 `clear_e5` 改为 `<= acc_clear`（直连），
`valid_e5` 保持 `<= !rst && valid_e4` 接原始 1 级 `cluster_reset`。

| 项 | `96fcc9f` | **`3e4609e`** | 判定 |
| --- | ---: | ---: | --- |
| **`clear_e5` hold 失败** | **7** | **0 / 344** | ✅ 全组清零 |
| `clear_e5` 最小值 / 均值 | −0.415 / — | **+0.118 / +0.727** | ✅ |
| **`valid_e5` hold 失败** | **0** | **3 / 344** | ⚠️ 两腿打地鼠 |
| **全核 hold 失败** | 7 | **3** | ✅ −4 |
| **THS** | −2.833 | **−1.174** | ✅ −1.66（降 59 %） |
| WHS | −0.415 | **−0.414** | 持平 |
| **WNS** | +0.053 | **+0.049** | ⚠️ 非负但更薄 |
| setup_internal / input / output | +0.053 / +0.191 / +0.092 | **+0.049 / +0.356 / +0.100** | input 大幅改善 |
| **LUT1** | 7,886 | **7,986** | +100 |
| Slice LUT | 65,656（15.16 %） | **65,734（15.17 %）** | +78 |
| 布线 / 路由错误 | 114,278 全通 | **114,382 全通 / 0** | ✅ |
| DRC | 1,022 | **1,022（完全相同）** | ✅ 无新增 |

**`clear_e5` 目标完全达成**：新增的 `e5_hold.tsv` 探针逐实例查了全部 688 个 E5 寄存器，
**344 个 `clear_e5` 全通过**（最差 +0.118、均值 +0.727），上一轮是 7 个失败、最差 −0.415。
这彻底验证了「问题在共享分支深度而非个别实例」的判断，且**不再需要任何坐标白名单**。

**剩余 3 条已全部从 `clear_e5` 转移到 `valid_e5`** —— 这是继 `exp_q`（`ee61630`）、
`partial_pending`（`0b9addb`→`96fcc9f`）之后**第三次两腿打地鼠**：加深一条腿，
违例交给同 cluster 的另一条。

**但这次有本质区别：`valid_e5` 整组比 `clear_e5` 薄得多。** 全量分布：

| 组 | hold < 0 | **hold < 0.15** | **0.15 ~ 0.3** | 最小值 |
| --- | ---: | ---: | ---: | ---: |
| `clear_e5` | 0 | **2** | 11 | +0.118 |
| **`valid_e5`** | **3** | **44** | **71** | −0.414 |

即 `valid_e5` 不是 3 个孤立坏点，而是整组偏薄（44 个低于 +0.15、71 个在 0.15~0.3）。

**WNS 复核结果正是跑之前预警的路径**：

```
Slack (MET) : +0.049ns
  Source:      weight_group[5].rd_row_q_reg[10]/C        (FDRE)
  Destination: weight_group[5].u_mm_tile_ram_weight/memory_reg_28/ADDRBWRADDR[12]  (RAMB36E1)
  Data Path Delay: 4.273ns  (logic 0.259ns 6.1 % / route 4.014ns 93.9 %)
  Logic Levels: 0
```

次差两条形状相同（`weight_group[4]` +0.088、`weight_group[1]` +0.088），
三条**全部 0 逻辑级、布线占比 ≥93.9 %** —— 纯物理距离，加缓冲无效。

**LUT1 对账**：`u_clear_reset` 精确 **176** = 44 × 4、`u_reset_buffer` 仍 **44**、
`u_pending_drain` **6**、`g_bank_capture` **138**，上轮 `g_pad_clear` 的 35 已归零。
设计侧净增 141，实测 +100（差额来自综合优化）。此前预估的「OR 上提可省 300 个 LUT2」
**未实现** —— LUT2 总量 35,911、Slice LUT 反而 +78。

**功能回归 12/12 PASS**，`overlapping_writes` 连续七轮逐位相同
（2,262 / 1,932 / 2,226 / 1,838），证实 `clear_e5` 延迟从 cluster 移到 block 后
有效语义不变。

结论：**全核仍未在 200 MHz 收敛**（hold 3，WHS −0.414）。十三组已零失败，
只剩 `rst` 一组 3 条 `valid_e5_reg/D`。但从数据看**setup 比 hold 更脆弱**：
`valid_e5` 无论加几级都要吃 setup，而 setup internal 只剩 **+0.049**，
且三条最差路径都是同形状的纯布线路径（0 逻辑级、布线 93.9~95.1 %）。
**建议先稳住 internal 那条纯布线路径**（place 约束或换 `rd_row_q` 位置，0 个 LUT1），
再回来处理 `valid_e5`，否则可能「修好 hold 却打穿 setup」。
[分组清零支路原始报告](evidence/soft16_group_clear_reset_3e4609e/README.md)

### 同步清零优先级：全核 14 条 hold 链清零，setup WNS +0.104

`66a39ff` 没有新增任何缓冲，反而**减少 50 个 LUT1**。做法是识别出 `valid_e5` 与
`clear_e5` 之间**已存在的语义优先级**：`v2_pe_acc` 的 soft16 分支本身是
`if (clear) … else if (row_shift) … else if (enable)`，`clear` 最高。
而 `valid_e5` 的**唯一消费者**是全仓库一处的 `.enable(valid_e5)`
（`v2_pe_cluster.sv:122`）。复位沿同拍 `clear_e5 ← 1` 与 `valid_e5 ← valid_e4`
一起被捕获，下一拍累加器先看 `clear_e5` 写 0，`valid_e5` 的取值被完全屏蔽。

| 项 | `3e4609e` | **`66a39ff`** | 判定 |
| --- | ---: | ---: | --- |
| **Setup WNS** | +0.049 | **+0.104** | ✅ 翻倍 |
| **Setup 失败端点** | 0 | **0** | ✅ |
| **Hold WHS** | −0.414 | **+0.049** | ✅ 由负转正 |
| **Hold THS** | −1.174 | **0.000** | ✅ 归零 |
| **Hold 失败端点** | **3** | **0** | ✅ 归零 |
| WPWS / 脉宽失败 | 1.732 / 0 | **1.732 / 0** | ✅ |
| 布线 / 路由错误 | 114,382 全通 | **114,309 全通 / 0** | ✅ |
| **LUT1** | 7,986 | **7,936** | −50 |
| Slice LUT | 65,734（15.17 %） | **65,636（15.15 %）** | −98 |
| DRC 条目 | 1,022 | **1,022（逐条相同）** | ✅ 无新增 |

**六类分解全部为正、无违例：** setup internal +0.104 / input +0.122 / output +0.325；
hold internal **+0.049** / input +0.054 / output +0.397。
六份 `routed_*.rpt` 的 `Slack (VIOLATED)` 计数**全部为 0**。

**两处 RTL 改动**（`v2_pe_cluster.sv` + `v2_pe_array.sv`，共 +10 / −10）：

```systemverilog
// v2_pe_cluster.sv：soft16 分支去掉复位项
`ifdef V2_SOFT16_PLANE
        valid_e5 <= valid_e4;
`else
        valid_e5 <= !rst && valid_e4;
`endif

// v2_pe_array.sv：删除 44 个 u_reset_buffer，rst 直接给 cluster
                .rst(rst),   // 原本 cluster_reset[col_base/24]
```

**复位窗口余量**：`valid_reset`（清 `valid_q`）是 `rst` 的 6 级延迟，`clear_e5` 是
`rst` 的 5 级延迟（4 级 `u_clear_reset` + 1 级寄存）。`clear_e5` 比 `valid_e5` 迟到 1 拍；
即便 `rst` 在中途断言，落在「`valid_e5` 已为 1、`clear_e5` 未到」窗口内的累加也会被
随后到来的 `clear_e5` 抹掉，`rst` 宽度 ≥ 3 拍即无残留。

**全扇出审计**（`audit/input_fanout.tsv`，24,709 端点，非最差 N 条）：
**hold < 0 为 0、setup < 0 为 0**。`rst` 组 3,771 端点 min_hold **+0.064** /
min_setup **+0.122**；最薄端口 `cfg_col[5]` / `cfg_col[6]` **+0.054**。

**LUT1 精确对账 7,986 → 7,936（净 −50）**，归一化集合差分（`lut1_diff.tsv`）：

| 归一化实例名 | 删 | 增 | 净 |
| --- | ---: | ---: | ---: |
| `g_pair[*].g_reset_block[*].u_reset_buffer` | 44 | 0 | **−44** |
| `g_pack[*].u_cluster/valid_e5_i_1` | 5 | 0 | **−5** |
| `g_lane[*].u_dequant/byte_shift_q[*]_i_1` | 32 | 31 | **−1** |
| `g_lane[*].u_dequant/exponent_q[*]_i_{2,3}` | 56 | 56 | 0（复制编号平移） |

`u_clear_reset` 仍是精确 **176**（44 × 4，分组清零支路完整保留）、`u_valid_reset` 12、
`g_bank_capture` 138、`u_pending_*` 12 —— 其它缓冲组一个都没动。
`valid_e5_i_1` 的 5 个反相器全部消失，反证新分支确实被编译（`route.tcl:107` 在
soft16 分支 `set defines {V2_SOFT16_PLANE}`）。

**最差路径换人（关键）**：删掉缓冲后布局重排，`3e4609e` 那条 0 逻辑级、
布线占 93.9 % 的 `rd_row_q_reg → weight BRAM ADDRBWRADDR` 路径**直接被甩出瓶颈位**，
无需任何 place 约束。新最差为
`u_mm_tile_ram_act/memory_reg_3/CLKBWRCLK → remaining_q_reg[9]/D`，
4.668 ns（logic 1.972 / route 2.696 = 57.8 %，**4 逻辑级** LUT5×1 + LUT6×3），
有逻辑可优化，不是纯距离。

**各阶段轨迹**：placed **−0.054** → opt **+0.893** → physopt **+0.110** → routed **+0.104**，
与历史各轮相同形态（布线从 opt 的乐观值上吃掉约 0.79 ns）。

**功能回归 12/12 PASS**，默认配置 `issues`（15360 / 9979）与
`overlapping_writes`（2262 / 1932 / 2226 / 1838）**与前七轮逐位相同**，
证明去掉 `valid_e5` 的复位项没有改变任何有效周期的行为。

结论：**`66a39ff` 在 200 MHz（5.000 ns）下全核 setup 与 hold 均满足**，
hold 违例链 7,719 → 1,899 → 1,284 → 1,261 → 237 → 46 → 8 → 7 → 3 → **0** 全部清零。
[同步清零优先级原始报告](evidence/soft16_sync_clear_priority_66a39ff/README.md)

### 两 tile 门级回放：适配器读到 6 个错位的 D 引脚

### 两 tile 门级回放：首个输出拍低 16 位相差 205

`724f633` 为功耗步骤加入了 2 tile 冒烟入口（`measure.py power2`）与分块 SAIF 注册。
分块注册解决了 `get_objects -r` 一次枚举整个门级层级导致三小时无输出的问题：
逐 scope 枚举 1,093,208 个 scope、3,189,398 个对象，每 20,000 个对象 `log_saif`
一次，`close_saif` 正常写出 **5.96 GB** `core.saif`。

2 tile 的 RTL 回放两种模式均通过（dense 5,760 issues / 7,377 周期，skip 2,880 / 4,535），
门级网表也完整导出并布通（113,385 / 113,385，0 路由错误）。但门级 scoreboard 在
**`cycle=2242`、`tile=0 plane=0 beat=0`** 失败，`beats=0`：

```
Fatal: mismatch tile=0 plane=0 beat=0
File: v2/sim/soft16/tb_stream.sv Line 88
```

三支只读探针复用同一快照，在失败边沿前 0.5 ns（`run 11207 ns`）停住，确认
`out_valid=1`、`out_row=7`、`out_col=0`、`beats=0`，即待校验的首拍；`out_lane_mask`
与 `out_last` 也与期望一致。偏差只在数据上：

| | 期望（`plane.mem` 第 1 行） | 实测 |
| --- | --- | --- |
| ACC lane 0 | `0xFFFFFD8D` = **−627** | `0xFFFFFE5A` = **−422** |
| FP32 lane 0 | `0xC41CC000` = **−627.0** | `0xC3D30000` = **−422.0** |

同一拍直接读核端口 `u_dut.out_acc_vec` 的低 16 位也是 `0xFE5A`，`out_fp32_vec` 也是
`0xC3D30000`，即**核输出端口本身已经是 −422，夹具忠实传递**；`fixture.svh` 对
`out_acc_vec` / `out_fp32_vec` / `flags` 的映射也完整唯一（2,048 / 2,048 / 65 行，
无重复无缺位）。因此 **+205 的偏差发生在核输出端口之前**。

探针同时发现一处**独立**缺陷：解析导出网表全部 2,048 个 `capture_q_reg[out_acc][N]`
实例，2,042 个正常、6 个的 `.D` 引脚偏移 +6（`Q` 端索引仍与实例名一致）：

| FF 实例 | `.D` 实际连接 |
| --- | --- |
| `capture_q_reg[out_acc][16]` | `result[out_acc][22]` |
| `capture_q_reg[out_acc][17]` | `result[out_acc][23]` |
| `capture_q_reg[out_acc][18]` | `result[out_acc][24]` |
| `capture_q_reg[out_acc][19]` | `result[out_acc][25]` |
| `capture_q_reg[out_acc][20]` | `result[out_acc][26]` |
| `capture_q_reg[out_acc][21]` | `result[out_acc][27]` |

网表顶层因此把核端口这 6 位标成未连接（`wire [21:16]NLW_u_dut_out_acc_vec_UNCONNECTED;`），
直接读核端口会看到 `zzzzzz`；`fixture.py` 按 `.D` 采样，取到的是
`result[out_acc][22..27]`，所以 TB 侧不回读到 `z`。该缺陷只污染 `[21:16]` 的观测：
首拍期望 `0xFFFFFD8D` 的 `[23:16]` 本身即 `0xFF`（分段为 `[31:24]=FF`、`[23:16]=FF`、
`[15:8]=FD`、`[7:0]=8D`），镜像后这 6 位取 bit 22..27，同为 `1`，因此仍显示 `0xFF`
而“看对上”，但它**不能**解释低 16 位的 +205，两个缺陷相互独立。

因此**功耗数值仍未取得**，`power.csv` 未生成。下一步应读 tile 0、plane 0 compute 完成后、
channel 0 第一次 `row_shift` 生效之前的 `PE[row 7, channel 0]` 累加值：为 `0xFD8D`
则查 drain 的选行/选通道与 FIFO，为 `0xFE5A` 则查该 PE 的实际操作数与累加使能。
读 PE 必须赶在第一次 drain 移位之前，不能沿用第 2,242 拍。另需注意 5.96 GB SAIF 的
`read_saif` 解析代价，稳态功耗可只截取数百拍窗口（`BW_SAIF_DURATION_NS` 已由环境变量控制）。
[功耗回放原始报告](evidence/soft16_power2_bg50_724f633/README.md)

### 裸核功耗回放：SAIF 注解通过，`report_switching_activity` 阻断

`e90e26b` 新增 `--bare-dcp` 与 `freeze-core`，让 16 GB/s 功耗回放直接驱动已收敛的
裸核网表。冻结、导出与门级回放全部通过，但**尚未取得 W / mJ 实测值**：流程在
`read_saif` 之后的一行可选诊断命令处中断。

| 项 | 结果 |
| --- | --- |
| `freeze-core` | ✅ DCP SHA256 `a7db1f1f…9edee920`，4 文件 0444 |
| 导出 + 时序门禁 | ✅ WNS +0.104 / WHS +0.049，0 失败；114,309 网络 0 错误 |
| dense 门级回放 | ✅ `BW_PASS`，7,657 拍，计数与 RTL 逐项一致 |
| dense SAIF 采集 | ✅ `core.saif` 5,858,131,366 B |
| **dense SAIF 注解** | ✅ **匹配 242,546 / 244,528（99.19 %）** |
| **dense 功耗报告** | ❌ **两次中断于 `report_switching_activity`** |
| **W / mJ** | **无** |

**阻断点**是 `v2/sim/bandwidth/power.tcl` 的
`report_switching_activity -file switching.rpt`，它没有给对象列表：

```
ERROR: [Vivado 12-1004] Please provide a list of objects.
ERROR: [Common 17-39] 'report_switching_activity' failed due to earlier errors.
```

`help` 显示该命令需要位置参数 `<objects>...`。这是 **`df301c8` 引入的潜伏缺陷**，
不是 `e90e26b` 造成的：`git show 66a39ff:v2/sim/bandwidth/power.tcl` 第 16 行已有此行，
而 `--bare-dcp` 之前 `measure.py` 一律走 `registered_power.tcl`，从未执行过这条分支。
补充测试的 `-all` 写法在同一位置报同样的错，**不能绕过**。

**附带发现：`read_saif` 的 `-out_file` 是性能黑洞。** 第二次运行在同一份 SAIF 上省略
该选项，墙钟从 **5 h 25 min 16 s** 降到 **6 min 47 s（48 倍）**，CPU 从 8 min 28 s 降到
6 min 50 s，匹配率完全相同。根因是 NFS 小写：

| 计数器 | 值 |
| --- | ---: |
| `wchar` | 4,297,664,989（4.30 GB 逻辑写入） |
| `syscw` | 39,231,782（3,923 万次写系统调用） |
| `write_bytes` | 115,336,081,408（115.3 GB 落盘） |
| 平均每次 `write()` | **109.5 B** |
| 写放大 | **26.8 ×** |

NFS 最小分配块 4 KB，每次 110 字节的写占满一块，稳态 2,921 次/秒即 11.7 MB/s。
CPU 占用仅 3.6 %，等待占 `read_saif` 墙钟的 97.4 %。
`read_saif` 帮助确认省略该选项时信息不落盘，因此改为按需启用：

```tcl
set saif_args [list -strip_path tb_bw/core]
if {[info exists ::env(BW_SAIF_MATCH)] && $::env(BW_SAIF_MATCH) ne ""} {
    lappend saif_args -out_file $::env(BW_SAIF_MATCH)
}
eval read_saif $saif_args core.saif
```

该改动已验证（Tcl `info complete` = 1；未设置 / 设值 / 空串三种状态构造出的命令均正确），
并同时省掉每次 **6.55 GiB** 的无用输出文件。

`report_switching_activity` 一行**保持原样**并加注释指向证据目录，使缺陷可见。
论文取数所需的「活动回注覆盖」证据由 `power.log` 的 `Design nets matched` 提供，
层次分解由 `power_hier.rpt` 提供，均不依赖 `switching.rpt`。
[裸核功耗回放问题记录](evidence/soft16_power_activity_dump_e90e26b/README.md)

### 裸核两 tile 功耗实测：dense 3.331 W / skip 3.738 W

`d843a93` 修掉 `report_switching_activity` 的阻断（改为传显式探针列表），并把层次报告并入
同一次 `report_power -hier`，于是一次 SAIF 注解即可同时得到摘要、层次、功耗值与探针报告。
两模式共用同一份已收敛 DCP（`a7db1f1f…9edee920`），各自生成 SAIF（dense 5,858,131,366 B /
skip 5,857,301,387 B）。`--resume` 复用已通过校验的采集，墙钟 **15 分 25 秒**。

| 项 | dense | skip |
| --- | ---: | ---: |
| **核心动态功耗** | **3.331 W** | **3.738 W** |
| 总片上功耗（含静态） | 3.712 W | 4.124 W |
| 拍数 | 7,377 | 4,535 |
| **端到端延迟** | **0.036885 ms** | **0.022675 ms** |
| **动态能耗** | **0.122864 mJ** | **0.084759 mJ** |
| SAIF 匹配 | 99 %（242,546 / 244,528） | 同 |

`component_status.txt` = `All requested hierarchy rows resolved.`，组件表合计与
`Dynamic (W)` 精确相等，`u_v2_pe_array` 层次值 1.954 W 与组件表 1954.0 mW 一致。

**组件分解**：PE array **58.66 % / 62.23 %**、Weight buffer **31.67 % / 28.25 %**，
两者合计 **90.3 % / 90.5 %**；其余为 dequant 3.8 / 3.4 %、drain 2.6 / 2.3 %、
sparse frontend 2.7 / 2.9 %、IA buffer 0.5 / 0.9 %。

**skip 功耗高 12.2 % 但能耗低 31.0 %**：PE 与 IA 的单位时间翻转率上升
（PE 占比 58.66 → 62.23 %，IA 18 → 34 mW），权重缓冲几乎不变（1055 → 1056 mW），
而周期数从 7,377 降到 4,535。节省的 38.105 µJ 中 PE 19.331 µJ、权重 14.969 µJ。

**未解决**：`pe_dsp` 探针为 0（`NO_PROBES`），另三组 `ia_bram` 8 / `weight_bram` 2 /
`drain` 16 全部 `OK`。根因已在 DCP 上逐层实测确定，是**「取前两根引脚」这一启发式对总线引脚无效**，
两层原因叠加：(1) `P*` 前缀 glob 同时命中 `PATTERNBDETECT`/`PATTERNDETECT`，二者字母序最前且未连接；
(2) 即使精确匹配 `P`，`get_pins $c/P` 返回的 48 根位引脚按 `P[47]→P[0]` 降序排列，
而本设计只接了 `P[35:0]`（`.P({NLW_..._UNCONNECTED[47:36], …})`），`lrange 0 1` 取到的
`P[47]`/`P[46]` 恰好都无连接。`P[20]` 实测有 1 个网络，48 根位引脚合计 36 个网络。
**不影响** `power.csv`、`component_power.csv`、99.19 % 的回注覆盖与「全部层次行已解析」结论，
仅缺 `activity_pe_dsp.rpt` 这一份人工抽查明细。

适用范围：本结果是**连续 2 个 tile**，论文中须与完整 **560 tile** 回放区分。
以两 tile 稳态功率乘完整延迟外推为 dense ≈28.71 mJ、skip ≈17.41 mJ，**属外推不属实测**；
完整回放受 SAIF 体积（≈1.29 TB）与门级仿真（≈125–155 h）限制，本机无法执行。
[裸核两 tile 功耗原始报告](evidence/soft16_power_bare_2tile_d843a93/README.md)

### 高稀疏端带宽扫描与 IA 宽口对照：W 写入是硬下限

在 high 档（BG 零组 90.5805 %）32 tile 上做了两轮扫描，`0252bae`：
窄口 6 档（16/20/24/27/28/32 GB/s）与 `IA_WINDOW_WRITE=1` 宽口 8 档（追加 64/128 GB/s）。

**窄口：`cycles − input_floor_cycles` 恒等于 521。**
$\text{cycles} = \lceil 3{,}133{,}440 / \text{service} \rceil + 521$，`service = min(rate×5, 136)` B/拍。
16 GB/s 时 skip 39,689 拍（下限 39,168），28 与 32 GB/s 两档 `input_cap_gbps` 均被钳到 27.2，
结果逐项相同（23,561 拍，7,424 拍 `load_only`，加速比 4.208352786384279）。

**宽口：IA 写口扩到 128 B，端到端延迟没有任何改善。**
`ia_writes` 从 23,040 降到 **1,440**（÷16，完全符合设计），但 `weight_writes` 恒为 **23,040**，
而输入下限 `input_floor_cycles = max(TILES×K, …)` 的**第一项 `TILES×K = 32×720 = 23,040` 就是 W 写入次数**。
收敛档宽口与窄口完全相同（23,561 拍 / 4.2084×），`sustained_payload_cap_gbps` 在所有宽口档位
（含 `input_cap_gbps` 达 51.2 的 64/128 GB/s）都被钳在 **27.2 GB/s**，因为真实操作数字节每拍恒为 8+128 = 136 B。

| GB/s | 窄口 skip | 宽口 skip | Δ |
| ---: | ---: | ---: | ---: |
| 16 / 20 / 24 | 39,689 / 31,856 / 26,633 | 同 | **0 / 0 / 0** |
| 27 / 28 / 32 | 23,732 / 23,561 / 23,561 | 23,758 / 23,591 / 23,564 | **+26 / +30 / +3** |
| 64 / 128 | — | 23,561 / 23,561 | — |

27/28/32 的小幅倒退可由 135 B/拍的**对齐损失**解释：宽口下 IA 必须整 128 B 对齐写入，
`service = 135` 无法整除利用；到 28 GB/s（`service ≥ 136`）损失收敛为 30 → 3 → 0。
dense 侧 16/20/24 三档逐位相同，27/28/32 宽口各多 1 拍。

**结论：只扩宽 IA 写口不能提速**，因为每拍必须写入 128 B 权重的约束没有被放宽。
要突破 27.2 GB/s 的有效载荷上限，必须让权重也不必逐行传输（权重常驻、或 W4 打包成更宽突发）。

自洽校验：`BW_PASS` 28/28；`issues` 恒为 dense 92,160 / skip 8,681；`writes == TILES*K` 全部 23,040；
`cycles == compute + drain + load_only + control` 全部成立；饱和档（窄口 28 vs 32、宽口 64 vs 128）
九项计数器逐项相同。
[高稀疏端带宽扫描与 IA 宽口原始报告](evidence/soft16_bg_bandwidth_0252bae/README.md)

### 权重驻留与逐 tile 重装：完整 gate projection 上的四组对照

上一节证明「每拍必须写 128 B W4 一行，因此 W 写入次数是硬下限」。本节直接检验结论的推论：
把权重常驻后，端到端能快多少。`22b173a` 只改 testbench 调度与脚本，四组共用同一 `v2_gemm_core`，
固定 **16 GB/s、200 MHz**，一次完整 gate projection `[50,720] × [720,2048]` 共 **56 个 tile**，
BG 稀疏率 90.58035714 %（`issues` dense 161,280 / skip 15,192）。

| 调度 | 模式 | cycles | W 写入 | 输入字节 | `load_only` | PE 利用率 | vs dense | vs reload |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `reload` | dense | 173,481 | 40,320 | 5,483,520 | 1,224 | 92.97 % | 1.0000× | 1.0000× |
| `reload` | skip | 69,045 | 40,320 | 5,483,520 | 40,916 | 22.00 % | **2.5126×** | 1.0000× |
| `resident` | dense | 173,913 | 5,760 | 1,059,840 | 1,656 | 92.74 % | 1.0000× | 0.9975× |
| `resident` | skip | 29,785 | 5,760 | 1,059,840 | 1,656 | 51.01 % | **5.8389×** | **2.3181×** |

**输入字节减少 80.68 %**（5,483,520 → 1,059,840）。`ia_writes` 两者同为 2,520 = 56×45，
差别全在 W：`reload` = 56×720 = 40,320，`resident` = 8×720 = 5,760（56/7 = 8 组）。
`compute_cycles`（dense 163,520 / skip 19,392）与 `drain_cycles`（8,736）四组完全相同，
证明驻留没有改动计算路径，skip 的差别全在 `load_only`：**40,916 → 1,656（降 95.9 %）**。
`reload skip` 暴露装载占其总周期的 59.3 %，驻留降至 5.6 %。

**`+gbps=16` 是端口准入上限，不是实测速率。** `service = 5×16 = 80` B/拍（`IA_WINDOW=1`
上限 256 B/拍未触及）。四组均满足 `load_compute_overlap + load_drain_overlap + load_only
= input_bytes / 80`，据此给出端口利用率：

| 调度 | 模式 | 端口占用拍 | 利用率 | 实际 GB/s | 瓶颈 |
| --- | --- | ---: | ---: | ---: | --- |
| `reload` | dense | 68,544 | 39.5 % | 6.32 | 计算 |
| `reload` | skip | 68,544 | **99.3 %** | **15.88** | **输入带宽** |
| `resident` | dense | 13,248 | 7.6 % | 1.22 | 计算 |
| `resident` | skip | 13,248 | 44.5 % | 7.12 | 计算 + 排空 |

因此 **2.3181× 混合了两个效应**（输入量减 80.68 % + 瓶颈从带宽迁到计算），
不是纯带宽改善；而 **5.8389× 是计算受限场景**（端口仅 44.5 %），代表架构的稀疏潜力。
两者不能混用。反证在 dense 侧：带宽本不是 dense 瓶颈，驻留对 dense 略损 +432 拍
（`load_only` 1,224 → 1,656，8 组 × 54 拍组边界等待），`speedup_vs_reload` = 0.9975。

**吞吐列口径**：`throughput_gmac_s` 分子恒为 `M*K*N = 73,728,000`。`resident skip` 报
495.07 GMAC/s，超过 `P×C × 200 MHz = 409.6 GMAC/s` 硬上限，证明该列是
**等效 dense 吞吐**（effective throughput），不是实际发射率。真实发射率为
15,192 / 29,785 = 0.510 MAC/拍/集群，与 `pe_util_pct` 51.01 % 一致。

自洽校验：`BW_PASS` 4/4；`issues` 四组匹配；`INPUT_WRITES ia=2520` 一致；
`weight_writes == TILES/reuse_tiles × K`；`cycles == compute + drain + load_only + control`；
`cycles × RATE × 5 ns ≥ input_bytes`；端口占用恒等式四组精确成立。
[权重驻留四组对照原始报告](evidence/gate_wreuse_22b173a/README.md)

### 双寄存器 ACC 快照：drain 与 compute 重叠 8,474 拍

上一节把权重常驻后，skip 的瓶颈已从输入端口迁到「计算 + 排空」。`6a37d3b` 在
`v2_pe_array.sv` 里给每个 PE 加一个 16 位 `drain_q`（B 寄存器）：`drain_start` 时 B 复制
`local_sums`（A），A 立刻可接受新 compute，B 由 output FSM 持有到 `last_transfer`。
`v2_gemm_core.sv` 相应改写四处语义（`ST_IDLE` 的 `drain_start` 不跳转 `ST_DRAIN`、
`cmd_ready` 追加 `!(drain && drain_active)`、`partial_pending` 追加保证、`drain_done`
改由 `drain_active` 驱动），并在 snapshot 模式下把 `shift_col` 恒置 0。

固定 16 GB/s、200 MHz，两档稀疏率 × 三种配置 × dense/skip 共 **12 组**，
每组 56 个 tile 一次完整 gate projection：

| 稀疏率 | 配置 | dense | skip | skip/dense |
| --- | --- | ---: | ---: | ---: |
| 23.9087 % | `reload` | 173,481 | 134,921 | 1.2858× |
| 23.9087 % | `resident` | 173,913 | 135,353 | 1.2849× |
| 23.9087 % | `snapshot_resident` | **165,439** | **126,879** | **1.3039×** |
| 90.5804 % | `reload` | 173,481 | 69,045 | 2.5126× |
| 90.5804 % | `resident` | 173,913 | 29,785 | 5.8389× |
| 90.5804 % | `snapshot_resident` | **165,439** | **21,311** | **7.7631×** |

**双寄存器本身的收益看 `speedup_vs_serial_resident`**：low dense 1.0512×、low skip 1.0668×、
high dense 1.0512×、high skip **1.3976×**。

机制：四组的 `compute_drain_overlap` **全部等于 8,474**，`exposed_drain_cycles` 从 8,736
降到 262，故 `cycles` 减少量精确等于 **8,474**（173,913−8,474=165,439；
135,353−8,474=126,879；29,785−8,474=21,311）。**收益绝对值恒定，相对增益只取决于基线长度**，
所以高稀疏端最大。三种单寄存器配置的 `compute_drain_overlap` 全为 0、`exposed_drain` 全为 8,736，
证明重叠由双寄存器带来。PE 利用率随之升至 dense 97.49 %、high skip 71.29 %。

反压定向测试（2 tile、`+stall_first=512`）：`blocked_snapshot=499`、`compute_drain=279`、
`stalled=512`、`BW_PASS`，说明 512 拍持续输出反压下属连续结果未被覆盖。

**三点限制**：`V2_ACC_SNAPSHOT` 从未综合布线，5 ns 仅为仿真时钟设定，`66a39ff` 的
WNS +0.104 / WHS +0.049 **不覆盖**本版本；`drain_q` 按 8×256 PE 推算约 **+32,768 FF**
（相对 83,193 约 +39 %），属代码推算非综合结果；`throughput_gmac_s` 在 high skip 报
691.92 GMAC/s 超过 409.6 上限，真实发射率 15,192/21,311 = 0.713 MAC/拍/集群。

自洽校验：`BW_PASS` 12/12 + 反压 1/1；`cycles == compute + drain − cd + load + ctrl` 12/12；
`cd > 0` 当且仅当 `snapshot_resident`；`cd ≤ min(compute, drain)`；`INPUT_WRITES ia=2520
weight=5760`；`high` 档 `reload`/`resident` 六组与 `22b173a` 逐拍相同。
[双寄存器 ACC 快照原始报告](evidence/gate_acc_snapshot_6a37d3b/README.md)

### 50 % BG 中间点：定位权重驻留的拐点

上一节只有 23.91 % / 90.58 % 两个端点，无法判断 `resident` 相对 `reload` 何时转为正收益。
`35238ba` 补上 50 % 档（`average_snapshot.py`），并支持用
`--matched-suite build/gate-acc-snapshot16` 复用 23.91 / 90.58 两档的同一份 `resident_w.mem`
（SHA256 `87f9770a…`）与同一 `generate_ia` 生成法，使三档唯一变量就是稀疏率。

三档同图（matched-suite，56 tile，16 GB/s，200 MHz）：

| BG 零组 | `reload` skip | `resident` skip | `snapshot_resident` skip | 双寄存器增益 |
| ---: | ---: | ---: | ---: | ---: |
| 23.9087 % | 134,921 | 135,353 | **126,879** | 1.0668× |
| **50.0000 %** | 92,841 | 93,273 | **84,799** | **1.0999×** |
| 90.5804 % | 69,045 | 29,785 | **21,311** | 1.3976× |

`skip / dense`（`snapshot_resident`）：1.3039× / **1.9510×** / 7.7631×。
三档 dense 逐拍相同（`reload` 173,481、`resident` 173,913、`snapshot` 165,439），
证明输入只在零掩码上不同，同图可比。

**中间点的价值**：`reload` 的 skip 周期随稀疏率单调下降，但 `resident` 不是。
50 % 档 `resident` 仍比 `reload` **慢 432 拍**，与 23.91 % 档精确相同。原因仍是首装量——
`resident` 每组建装 132,480 B（720 W 行 + 315 IA 窗），`reload` 每 tile 装 97,920 B
（720 + 45），差 34,560 B ÷ 80 = **432 拍**。只有高稀疏端计算短到让装载无法隐藏时，
权重驻留才转为正收益（90.58 % 档 −39,260 拍）。两个端点各自都不足以定位这个拐点。

`load_compute_drain_overlap` 随稀疏率单调上升：760（23.91 %）→ **1,292（50 %）** → 5,016（90.58 %），
而 `compute_drain_overlap` 第 6 次给出一致的 **8,474**、`exposed_drain` 恒为 **262**。
至此该常数已在 6 组独立输入（3 档 × 2 数据源）上验证。

**两套 50 % 数据不可混用**：归档 Phase P 版（`--replay build/phasep-full-96l85t12`，
`act.mem` `9d6b097f…` / `weight.mem` `ce747e99…` 已与 `workload.json` 核对）给出
`reload skip` 94,057、`resident skip` 94,489、`snapshot skip` 86,015，比 matched-suite
各多 **1,216 拍 `compute`**。零组总数同为 10,080，但零组落在哪些 K 位置不同，
窗口填充效率因此不同。三档趋势图必须用 matched-suite；Phase P 版只用于说明真实工作负载。

自洽校验：`BW_PASS` 6/6 + 6/6；`cycles == compute + drain − cd + load + ctrl` 12/12；
`cd > 0` 仅 `snapshot_resident`；`cd ≤ min(compute, drain)`；`snapshot_wait == 0`；
`INPUT_WRITES ia=2520 weight=5760`；`unique_zero_groups = 10,080 = 20,160/2`，`issues` 精确 2:1。
[50 % BG 六组对照原始报告](evidence/gate_snapshot_bg50_35238ba/README.md)

### 128 B IA 写口与双 ACC 快照的 200 MHz 裸核：setup 未闭合，hold 缺口与快照无关

上一节的快照收益只来自功能回放，`V2_ACC_SNAPSHOT` 从未综合。`9ca27d5` 新增
`bash v2/scripts/route_standalone_core.sh --window-snapshot|--window-serial --postroute-opt`，
把 gate projection 的 128 B IA 写口与 64 路排空放进两个只差 `V2_ACC_SNAPSHOT` 的裸核 profile，
同一 5 ns OOC 预算、同一优化策略，并对失败轮做一次 `ExploreWithHoldFix`：

| 指标 | `--window-serial` | `--window-snapshot` |
| --- | ---: | ---: |
| WNS / setup 失败（首次） | **+0.017 / 0** | **−0.041 / 4** |
| TNS | 0.000 | −0.078 |
| WHS / hold 失败（首次） | **−0.436 / 64** | **−0.436 / 65** |
| THS | −27.917 | −28.331 |
| 可布 / 已布通 | 115,073 / 115,073 | 147,698 / 147,698 |
| 补救后 WNS / setup 失败 | +0.017 / 0（不变） | **−0.010 / 1** |
| 补救后 WHS / hold 失败 | −0.436 / 64（不变） | −0.436 / **64** |
| Slice LUT / FF | 66,189 / 77,892 | 80,133 / 111,012 |

两组都完整布通（0 路由错误、DRC 0 error），**都没有在 5 ns 下闭合**，`stage.txt` 均为
`routed_timing_failed`。快照版的 4 条 setup 违例 TNS 恰为四条 slack 之和（0.078），
最差一条 `valid_q_reg[3]` → `g_pair[2].g_pack[63].u_cluster/valid_e5_reg/D` 的数据通路
4.760 ns 中走线占 4.537（95.3 %）；四条终点里三条是 `valid_e5` / `clear_e5` / `drain_active`
这类控制接收端。补救轮把 setup 收到 −0.010，但唯一剩余违例是 `rst` → `drain_active_reg/D`，
8 级逻辑中有 7 个是它自己插入的 LUT1 保持缓冲。

**快照银行本身不是关键路径**：`report_snapshot_paths.tcl` 按综合名匹配到
`matched_drain_registers=32768`，四份 `snapshot_{setup,hold}_{to,from}_bank.rpt`
在布线后与优化后**均为 0 违例**。代价体现在资源——FF **+33,120（+42.5 %）**、
LUT **+13,944（+21.1 %）**、可布网络 +32,625，BRAM 320 与 DSP 340 不变；
其中 32,768 正是 `drain_q`，其余 352 为控制逻辑（此前按代码推算 +32,768 偏低 1.1 %）。

hold 缺口与快照无关：两组最差 hold 都是 `act_we` → `g_lane[0..15].g_present.u_mm_tile_ram_act/memory_reg_{0..3}/ENARDEN`
的 **−0.436 ns**（16 lane × 4 bank = 64 条，数据通路 0.510 ns **全为走线、0 逻辑级**），
根因仍是 `core_ooc.xdc` 的 `set_input_delay -min 0.000`；`routed_hold_internal/output.rpt` 均为 0。
快照版多出的第 65 条是 `out_ready` → `drain_active_reg/D`（−0.414），也是补救轮唯一清掉的路径——
`THS` 差值 28.331 − 27.917 = 0.414 与它精确相等，补救后 hold 侧两配置完全对齐。

**引用限制**：这两份 DCP 都不能宣称时序闭合，也不能据此说「快照版可在 200 MHz 运行」；
需要同时给出 setup 与 hold，并注明 hold 缺口是 OOC 接口预算不足的建模产物。
[200 MHz 裸核布线原始报告](evidence/gate_snapshot_200m_9ca27d5/README.md)

### Phase Q expert 算子：三组 L64 配置的端到端周期收益

`084f1e7` 新增 `v2/sim/soft16/phaseq_expert.py`，把 block 6 / head 0 实采的 9 个 expert 算子
（7 个 4-bit Linear + QK/PV 两个 INT8 双 pass 算子）在相同采样数据上跑三组 L64 回放，
输入带宽统一 16 GB/s、时钟换算按 5 ns。33 次 VCS 回放全部 `BW_PASS`，退出码 0：

| 配置 | BG skip | 排出 | 权重调度 | block 周期 | 延迟 ms | GMAC/s | vs dense | vs skip |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 关 | 串行 | 每 tile 重载 | 1,134,174 | 5.6709 | 59.10 | 1.0000 | 0.6506 |
| `skip_l64` | 开 | 串行 | 每 tile 重载 | 737,942 | 3.6897 | 90.83 | 1.5369 | 1.0000 |
| `skip_l64_snapshot_reuse` | 开 | snapshot + 重叠 | 宽 IA 写口、7 tile 复用 | **649,682** | **3.2484** | **103.17** | **1.7457** | **1.1359** |

周期分解（已按 15 个注意力头实例折算，`cycles = compute + drain − overlap + load + control` 三组均成立）：
drain 恒为 108,108 拍；快照组把其中 **83.19 %** 与 compute 重叠；权重字节从 31,390,464 降到
**4,484,352（14.29 %）**，IA 字节只增 1.11 %。三组最紧的端口占用是 9.96 B/cycle，
远低于 16 GB/s ÷ 200 MHz = 80 B/cycle，因此**本轮不是带宽受限**。
算子层面 skip 收益随实测跳过率单调上升（`pv` 85.62 % → 2.758×，`k/v_proj` 25.15 % → 1.29×），
快照增量集中在权重小、复用高的 `qk`（1.4675×）与 `pv`（1.4144×）。

**引用限制**：这是 `BG_PE_BEHAVIORAL` 行为回放的周期数，不是门级、不是功耗；
200 MHz / 5 ns 只是周期到时间的换算，同 RTL 的宽 IA 写口裸核 OOC 仍为 `routed_timing_failed`
（setup −0.041 / hold −0.436，见上一节），不能据此宣称时序闭合。
[Phase Q expert 回放原始报告](evidence/phaseq_expert_084f1e7/README.md)

### PV 的低/高 W4 分量并排：单头 1.75×–1.95×，整块 −4 % ~ −10 %

`17e4a80` 让 PV 的 low 与 high 两个 W4 分量并排占用 128 列（各 64 列），共享同一次激活发射与同一次 drain，
原串行布局保留为默认对照（`--pv-layout serial`）。同一份 PV 样本、同一 16 GB/s 预算下的单算子对比：

| 配置 | serial 发射 | paired 发射 | drains | serial 周期 | paired 周期 | `serial_to_paired_speedup` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 12,712 | 6,356 | 56 → 28 | 15,843 | 8,115 | **1.9523×** |
| `skip_l64` | 1,828 | 914 | 56 → 28 | 5,744 | 3,043 | **1.8876×** |
| `skip_l64_snapshot_reuse` | 1,828 | 914 | 56 → 28 | 4,061 | 2,316 | **1.7535×** |

发射、drain、compute 三项**同时精确减半**，说明并排把 PV 整条列通路折叠了一半，
而非只省掉一次 drain；tile 数 14 → 7，激活扫描与权重载荷同比例减半（IA 25,424 → 12,712 B、
权重 406,784 → 203,392 B，单头单组）。整块 expert（`--pv-layout paired`，33 次回放全 `BW_PASS`）：

| 配置 | serial 周期 | paired 周期 | 周期变化 | 延迟 ms | GMAC/s |
| --- | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 1,134,174 | 1,018,254 | **−115,920（−10.22 %）** | 5.0913 | 65.83 |
| `skip_l64` | 737,942 | 697,427 | **−40,515（−5.49 %）** | 3.4871 | 96.11 |
| `skip_l64_snapshot_reuse` | 649,682 | 623,507 | **−26,175（−4.03 %）** | 3.1175 | 107.50 |

**口径警告**：`report_block` 的 `speedup_vs_dense` 从 1.7457× 变成 1.6331×，**不是性能退化**——
dense 基线被 paired 拉快了 10.22 %，snapshot 端只减 4.03 %，比值必然收缩。
PV 在 dense 块占 20.96 %、在 skip 块占 11.68 %，与三个降幅单调一致。可比的是绝对周期与
`pv_comparison.csv` 的 `serial_to_paired_speedup`。三个 Δ 全部能被 15 个头实例整除并与单算子逐项吻合
（compute 6,636×15、drain 1,092×15、重叠 780×15），8 个非 PV 算子在两轮中逐位相同。

**引用限制**：同样是 `BG_PE_BEHAVIORAL` 行为回放；并排布局需要 128 列物理通路，
本轮**未做**该布局的综合与布线，其资源与时序代价未知；OOC 仍未闭合，不能宣称 200 MHz 可用。
[PV 并排布局原始报告](evidence/phaseq_pv_paired_17e4a80/README.md)

### hold 修复的 200 MHz 复验：hold 清零，setup 塌到 −2.43（负结果）

`3f25e4e` 把宽写使能拆成四条局部支路、把快照所有权寄存器的同步复位接到专用 `R` 引脚、
按行对和每 24 列复制 E4 valid，并在 `v2/impl/route.tcl` 里为宽口 OOC 追加
`set_property HD.CLK_SRC BUFGCTRL_X0Y16 [get_ports clk]`（取自板级寄存顶层的实际 BUFG 站点）。
用同一命令复验两组：

| 指标 | 单 ACC 修前 | **单 ACC 修后** | 双 ACC 修前 | **双 ACC 修后** |
| --- | ---: | ---: | ---: | ---: |
| WNS / setup 失败 | +0.017 / 0 | **−2.430 / 1,458** | −0.041 / 4 | **−2.514 / 10,085** |
| TNS | 0.000 | −1,364.370 | −0.078 | −3,374.877 |
| WHS / hold 失败 | −0.436 / 64 | **+0.033 / 0** | −0.436 / 65 | **−1.410 / 2** |
| THS | −27.917 | **0.000** | −28.331 | −1.415 |
| 补救后 WNS / setup 失败 | +0.017 / 0 | −1.248 / 1,303 | −0.010 / 1 | −2.637 / 9,791 |
| 补救后 WHS / hold 失败 | −0.436 / 64 | +0.033 / 0 | −0.436 / 64 | −1.142 / 13 |

**hold 目标达成**：`act_we → BRAM ENARDEN` 那 64 条全部消失，单 ACC 首次布线即 WHS +0.033、THS 0.000，
`routed_hold_internal/output.rpt` 仍为 0 违例；双 ACC 只剩 2 条（最差 `rst → drain_done_reg/D`，−1.410）。
**但 setup 从「几乎通过」塌成全核失败**，失败端点 0 → 1,458 / 4 → 10,085，
起点集中在 `FSM_sequential_core_cs_reg[1]`（753 / 6,415 条）、`u_drain_active`（2,713 条）
与 `cfg_col[7]`（312 / 116 条），即核状态机、排空有效位与配置总线的全域分发。

**塌陷点在布线**：单 ACC 在 `phys_opt` 时仍是 **−0.003 / 4**（与修前同量级），`routed` 才变成 −2.430 / 1,458；
修前同样流程布线还能把 −0.026 收成 +0.017。

**原因是约束放大了 hold 压力，布线器用绕线换 hold**：

| 项 | 修前 | 修后 |
| --- | ---: | ---: |
| `[Timing 38-242] HD.CLK_SRC … is not set` 告警 | 6 次 | **0 次** |
| 输入路径 DCD（SCD 恒 0） | 0.537 | **1.567–1.899** |
| 布局阶段 hold 违例（单 / 双 ACC） | 25,127 / 32,836 | **38,744 / 75,580** |
| `route_design` 耗时（单 / 双 ACC） | 4:51 / 5:18 | **1:13:52 / 49:17** |

时钟插入延迟增加约 1.0–1.3 ns，而输入仍是 `set_input_delay -min 0.000`，每条输入→FF 的 hold 要求
被整体抬高同样幅度。内部路径不受影响——最差 setup 的 `Clock Path Skew` 只有 **0.148 ns**
（DCD 1.899 / SCD 1.769），所以 setup 不是偏斜问题，而是走线：最差路径
`FSM_cs_reg[1] → g_lane[7]…/memory_reg_0/ADDRBWRADDR[9]` 的 6.846 ns 中走线占 6.174（90.2 %），
其中一条 **fo=64 的共享地址网络被拉到 3.403 ns**（驱动 `SLICE_X83`、终点 `RAMB36_X4`）。

快照银行也首次出现违例：`snapshot_setup_to_bank.rpt` 由 0 → **20 条**（最差 −1.311，
`FSM_cs_reg[1] → g_pair[1].g_pack[231]…drain_q_reg[10]/D`），其余三份仍为 0；
`matched_drain_registers` 仍为 32,768，说明银行结构未变，退化和 setup 共用那条被拉长的分发网络。

补救轮行为也不一致：单 ACC 把 −2.430 收到 −1.248；双 ACC 的 setup 反而从 −2.514 变成 −2.637，
hold 条数 2 → **13**、THS −1.415 → −11.305，最差 hold 换成 `compute_bank[3] → …/ADDRBWRADDR[7]`，
与 setup 失败端点重合，是典型的 setup/hold 对冲。

**结论与限制**：hold 修复本身有效，但本轮净结果比修复前更差，两份 DCP 仍为 `routed_timing_failed`，
不能作为 200 MHz 可运行的证据。RTL 改动本身尚无证据表明有害（单 ACC 布局阶段 WNS 仍接近 0，
资源仅 LUT −7 / FF +186）。若要分离变量，应撤掉 `HD.CLK_SRC` 单独重跑，或先给输入补正的
`set_input_delay -min`，后者会改变 OOC 合同语义，需同步更新 `impl/README.md` 与 `docs/INTERFACE.md`。
[hold 修复复验原始报告](evidence/gate_snapshot_200m_3f25e4e/README.md)

### 板级寄存顶层的 200 MHz 实现：窄口与宽口双 ACC 都通过

上一节的两份 OOC DCP 都未收敛，但那是裸核接口预算造成的建模问题。`3f25e4e` 同时补了板级入口
`--registered-window-serial|--registered-window-snapshot`，`a6c094b` 上用它们实现同一个 1,024 bit
IA 端口的两组配置。板级顶层 `v2_resident_registered` 走 `vc709_registered.xdc`，用真实差分时钟
（H19/G18）、`u_bufg` 和每端口位一对 launch/capture FF，**不含** `HD.CLK_SRC`，也不启用
`V2_BARE_L64_WRITE_BUFFERS`：

| 指标 | 板级 serial | 板级 snapshot |
| --- | ---: | ---: |
| `stage.txt` / 退出码 | **complete / 0** | **complete / 0** |
| WNS | **+0.162** | **+0.005** |
| setup 失败 | **0** | **0** |
| WHS | **0.000** | **0.000** |
| hold 失败 | **0** | **0** |
| 脉宽失败 | 0 | 0 |
| 可布 / 已布通 / 路由错误 | 114,493 / 114,493 / 0 | 147,095 / 147,095 / 0 |
| Slice LUT / FF | 60,682 / 84,246 | 74,627 / 117,277 |
| DRC error | 0 | 0 |

八份 `routed_{setup,hold}_{input,internal,output,through}.rpt` 全 0 违例，`routed_setup_endpoints.tsv`
只有表头。两组都**首次布线即收敛**，未触发 `--postroute-opt`。

**收敛过程与 OOC 相反，布线阶段是改善 setup 的**：

| 阶段 | serial | snapshot |
| --- | ---: | ---: |
| `opt_timing` | +0.741 / 0 | +0.628 / 0 |
| `placed_timing` | +0.243 / 0 | **−0.221 / 836** |
| `physopt_timing` | +0.243 / 0 | −0.141 / 36 |
| `routed_timing` | **+0.162 / 0** | **+0.005 / 0** |

上轮 OOC 的塌陷因此可以归到约束而非 RTL：`HD.CLK_SRC` 把输入 DCD 抬到 1.57–1.90 ns 后，
布局阶段产生 3.9 万–7.6 万条 hold，布线器被迫用绕线换 hold；板级有真实收发寄存器对齐时钟通路，
布局阶段 hold 只有 3.1 万–3.7 万条且全在核内，布线器正常消化。

**上轮指认的两个瓶颈在板级都不成立**：

| 项 | OOC `3f25e4e` | 板级本轮 |
| --- | ---: | ---: |
| IA 地址 setup 失败端点 | 704（每版） | **0** |
| 最差 IA 地址 slack | −2.43 / −2.51 | **+0.276 / +0.113** |
| `drain_q` 相关失败端点 | 8,934（占 10,085 的 88.6 %） | **0** |
| `snapshot_setup_to_bank` / `from_bank` | 20 条 / 0，最差 −1.311 / +0.717 | **0 / 0，最差 +0.168 / +0.584** |
| `matched_drain_registers` | 32,768 | **32,768** |

IA 地址路径在板级仍有 3.394 ns 的 65 扇出网络，但有 0.276 ns 余量，因为发射端 `launch_q_reg`
与接收端 BRAM 的时钟同步增长（SCD 5.039 / DCD 4.282）。快照捕获在板级只剩
`launch_q_reg[compute] → g_pair[2].g_pack[21]…drain_q_reg[10]/CE` 的 4.492 ns 走线，slack 为正。

**下一处真正的瓶颈是权重 BRAM 与 PE 之间的通路**。两组的最差内部路径都在权重组：

| 配置 | slack | 起点 → 终点 | 数据通路 |
| --- | ---: | --- | --- |
| serial | +0.162 | `g_weight_group[6].wr_row_q_reg[8]/C` → `…u_mm_tile_ram_weight/memory_reg_4/ADDRARDADDR[10]` | 3.878 ns（逻辑 0.236 / 走线 3.642，**0 逻辑级**） |
| snapshot | **+0.005** | `…u_mm_tile_ram_weight/memory_reg_23/CLKBWRCLK` → `g_pair[3].g_pack[213]/g_abs_w4[2]/magnitude_e1_reg[8]/D` | 4.377 ns（逻辑 1.800 / 走线 2.577） |

snapshot 这条的成因是 **RAM 侧 SCD 5.101 ns 比目标 FF 的 DCD 4.434 ns 深 0.667 ns**，
再叠加 BRAM 输出 1.800 ns，几乎吃掉全部预算。这与快照控制无关，是权重读出本身的结构。

资源对照：宽 IA 写口相对窄口板级基线 `a4d9244`（59,860 / 83,193 / +0.146）为
**LUT +822、FF +1,053、WNS +0.016**；双 ACC 快照再加 **LUT +13,945、FF +33,031（+39.2 %）、WNS −0.157**，
其中 32,768 是 `drain_q`，其余 263 为控制逻辑。

**引用限制**：这是板级寄存顶层的结果，含真实时钟树与端口寄存器；**裸核 OOC 仍未收敛**，两者不可互换引用。
snapshot 的 +0.005 ns 属脆弱通过（`routed_hold_output.rpt` 为 0.000 ns 恰好满足），
未做重跑重复性验证。外部 DDR 与真实 IO 时序不在本实验范围内。
[板级 200 MHz 原始报告](evidence/registered_window_200m_a6c094b/README.md)

### 300 MHz 裸核：WNS −4.640 ns，40.66 % 端点失败，补救轮两侧均恶化（负结果）

`d0cf23d` 新增 `--300mhz`（`core_clk` 周期 3.333 ns，从综合一路传到补救轮的检查点复核），
RTL 与 200 MHz 对照逐字节相同。同一 8×256、64 路、双 ACC 快照裸核在 VC709 上：

| 指标 | 5.000 ns（`3f25e4e` snapshot） | **3.333 ns（`d0cf23d`）** |
| --- | ---: | ---: |
| WNS / setup 失败 | −2.514 / 10,085 | **−4.640 / 109,620（269,589 的 40.66 %）** |
| TNS | −3,374.877 | **−132,203.266** |
| WHS / hold 失败 | −1.410 / 2 | −1.409 / 17 |
| THS | −1.415 | −5.724 |
| WPWS / 脉宽失败 | 1.732 / 0 | 0.898 / 0 |
| 可布 / 已布通 / 路由错误 | 147,700 / 147,700 / 0 | 148,160 / 148,160 / **0** |
| Slice LUT / FF | 80,247 / 110,980 | **96,396 / 111,407** |
| BRAM / DSP | 320 / 340 | 320 / 340 |

四条可直接引用的结论：

1. **setup 在 `route_design` 阶段塌陷**：`opt −0.854 → place −2.448 → physopt −2.361 → routed −4.640`
   （TNS −59k → −132k）；同期 hold 从 81,295 条被修到 17 条（THS −23,389 → −5.724），
   `route_design` 耗时 **1 h 21 min 08 s**。布线器仍在用绕线换 hold。
2. **单一物理瓶颈是 `ADDRBWRADDR` 共享地址网络**：最差 setup 数据通路 7.681 ns 是目标周期的 **2.30 倍**，
   其中走线 6.951 ns（90.5 %）、逻辑仅 5 级 0.730 ns；setup 与 hold 的最差终点同为
   `g_lane[13]/…/memory_reg_*/ADDRBWRADDR`，hold 91 条中 64 条来自 `compute_bank[9]` 指向同一网络。
3. **快照银行不再全零**：`matched_drain_registers=32768` 不变，但
   `snapshot_setup_{to,from}_bank.rpt` 各 **20** 条违例、`snapshot_hold_to_bank` **10** 条。
   此前 `9ca27d5`/`3f25e4e` 的「快照银行 0 违例」**只在 5.000 ns 下成立**，不可外推。
4. **`--postroute-opt` 净效果为负**：WNS −4.640 → **−5.305**，THS −5.724 → **−74.124**，
   hold 失败 17 → **91**；唯一改善是 `snapshot_hold_to_bank` 10 → 1。

**引用限制**：裸核 OOC 结果，不含板级时钟树与 IO 寄存器，不能据此推断板级顶层 300 MHz 表现；
`rc=1` 是「时序未收敛」的约定返回码，不是脚本失败。
[300 MHz 裸核原始报告](evidence/gate_snapshot_300m_d0cf23d/README.md)

### 七投影融合为四个 GEMM：block 6 上 −3.85 % 周期，GOPS 234.89 → 244.30

`d24f201` 新增 `v2/scripts/run_phaseq_linear.sh`，把七个投影按 `QKV → O → Gate/Up → Down`
拼成四个 GEMM（权重沿输出通道拼接后按 256 列切 tile），暂时排除 QK 与 PV。
同一输入、同一 16 GB/s 预算、三组硬件配置下与独立布局对比：

| 配置 | separate 周期 | fused 周期 | 节省 | separate GOPS | fused GOPS | 加速比 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 799,959 | **774,752** | 25,207 | 156.680 | **161.778** | **1.0325×** |
| `skip_l64` | 570,842 | **550,632** | 20,210 | 219.566 | **227.625** | **1.0367×** |
| `skip_l64_snapshot_reuse` | **533,612** | **513,056** | **20,556** | **234.885** | **244.296** | **1.0401×** |

MAC 总量两布局都是 **313,344,000**（脚本断言相等），`separate` 的 533,612 拍 / 234.885 GOPS
与归档重算值逐位吻合，可作独立校验。节省周期的构成（snapshot）：
compute 15,443 + drain 1,092 − 重叠 950 + load_only 4,968 + control 3 = **20,556**，
恒等式成立。传输侧 job 7 → 4、tile 273 → 266、drain 1,092 → 1,064，
IA −40,320 B = 7 tile × 5,760 B，权重 −92,160 B。

收益**全部来自 QKV**：`q_proj(960)+k_proj(320)+v_proj(320)` 分开是
`4+2+2 = 8` 个 256 列 tile，拼成 1600 列只需 7 个，每 M tile 行省 1 个；
`k_proj`/`v_proj` 单独跑时 PE 映射利用率只有 52.28 %（N=320 的尾 tile 仅 64 列有效），
拼进 QKV 后被 Q 的剩余列填满，整组从 69.22 % 抬到 **77.57 %（+8.35 pp）**。
`gate_up_proj` 因 2048 恰好整除 256，只省 1,695 拍（jobs 去重的固定开销）。
`o_proj` 与 `down_proj` 是单投影，周期、发射率、利用率、tile 数**逐位相同**，
这是「收益确实来自融合」的最强对照。

**口径警告**：此前的 215.00 GOPS 含 QK 与 PV（335,136,000 MAC），本轮只含七个投影
（313,344,000 MAC），**分母不同，不能直接比大小**；可比的是同一口径下的
`separate → fused`（1.0401×）。

**引用限制**：`BG_PE_BEHAVIORAL` 行为回放的周期数，不是门级、不是功耗；
200 MHz / 5 ns 只是周期→时间的换算，OOC 仍未闭合，不能宣称时序可用。
[七投影融合原始报告](evidence/phaseq_linear_fused_d24f201/README.md)

### PV 窗口回放首测：RTL 5,737 拍通过，门级功耗在首拍 mismatch 中断

`5d7b2f6` 新增 `pv_window_replay.py`，在板级收敛的 snapshot DCP（`a6c094b`）上连续发射 3 个单头
PV（21 tile、4,358,400 次运算、16 GB/s），先跑完整 RTL 轨迹再按 7 个窗口采集门级 SAIF 功耗。
`5d7b2f6` 上首次运行的结果分两半：

| 阶段 | 结果 |
| --- | --- |
| RTL 21 tile（VCS 记分板） | **PASS：5,737 拍 / 151.94 GOPS**，`cycles = compute 4,148 + drain 3,276 − 重叠 2,220 + load 532 + control 1` 恒等式成立 |
| `first_load` 门级窗口 | **通过：`u_dut` 动态 1.102 W**（SAIF 注解 97 % 网络；器件 Total 1.518 W / Dynamic 1.163 W / Static 0.355 W） |
| `early_refill` 门级窗口 | **失败：`Fatal: mismatch tile=0 plane=0 beat=0`**（t = 4,747.5 ns） |
| 其余 5 窗与 `energy.json` | **未产出**——`sampled_full_trace_estimate`、`long_gops_per_w_at_resident_reference` 均不可用 |

失败点是 golden 记分板在**首个输出拍**的比对（`tb_stream.sv` 的 `$fatal("mismatch")`），
仿真在 cycle ≈ 950 提前 `$finish`，随后 `check_window_counters` 报
`Gate/RTL divergence at cycle: expected 1344, got 950`——后者只是后果。
`first_load` 通过不能证明门级正确：它是 0 issue / 0 beat 的纯装载窗，记分板从不触发。
该签名（门级回放 tile 0 / plane 0 / **beat 0** 首拍 mismatch）与 §5 记录的旧功耗夹具缺陷同签名，
但 `5d7b2f6` 已重写绑定路径，本轮未做位级审计，不能断定同一根因。

**引用限制**：1.102 W 只是单个 532 拍纯装载窗的数字，不能外推到整条轨迹；RTL 吞吐数字不受此失败影响。
[PV 窗口首测原始报告](evidence/pv_window_power_5d7b2f6/README.md)

### 10×128 与 8×256 的完整 Expert block 对比：新阵列慢 22 %–28 %，只有 PV 变快

`48844ae` 把 `soft16` 默认阵列重切为 10 行 × 128 列，并新增 `v2/scripts/run_phaseq_block.sh`。
`--compare` 用同一份 block 6 / head 0 输入、同一 16 GB/s 预算依次跑两种阵列，覆盖
dense、BG 稀疏跳过、稀疏跳过 + 双 ACC 快照 + 权重复用三组配置：

| 配置 | 8×256 周期 | 10×128 周期 | 变化 | GOPS 8×256 → 10×128 | `speedup_10x128_vs_8x256` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `dense_l64` | 993,047 | 1,272,941 | +28.19 % | 134.99 → 105.31 | **0.7801** |
| `skip_l64` | 677,217 | 902,330 | +33.24 % | 197.95 → 148.56 | **0.7505** |
| `skip_l64_snapshot_reuse` | 602,951 | 833,252 | +38.19 % | 222.33 → 160.88 | **0.7236** |

两种阵列内部的稀疏收益方向一致（`snapshot` vs dense：8×256 **1.6470×**，10×128 **1.5277×**），
但 10×128 在每个配置上的绝对周期都更长，`speedup_10x128_vs_8x256` 三项全部小于 1。

**机制**：`soft16` 每 tile 的代价由 `4k` 主导，与 P、C 无关（k=768 时两阵列都是 ~3,240–3,330 拍/tile），
而 tile 数从 **287 增到 400（+39.4 %）**：`ceil(50/P)` 由 7 降到 5（省 28.6 %），
但 `ceil(N/C)` 因 C 减半而翻倍。总槽位只省 12.9 %，每 tile 宽度却从 2,048 MAC 降到 1,280 MAC。
带宽不是瓶颈（dense 平均输入 6.26 → 3.48 GB/s，预算 16 GB/s，总字节还少 24 %）。
唯一变快的是 **PV**（`N=64 ≤ 128`，列方向都只需 1 个 tile，只剩 M 方向 7→5）：
单头 `dense_l64` 121,725 → 82,620 拍（1.473×）、`skip_l64` 1.656×、`snapshot` 1.544×。
10×128 的 `issue_rate_pct` 与 `mapped_pe_util_pct` 反而更高（90.6 % / 87.6 % vs 87.2 % / 70.2 %），
但那是相对更小的阵列算的，绝对周期仍更多——利用率不能跨阵列比较。

两条独立恒等式在两组阵列 × 三个配置上均成立：组级
`cycles = compute + drain − overlap + load_only + control`，block 级
`block_cycles = Σ groups.cycles + 14 × (qk + pv 单头周期)`。
`block_macs` 两边同为 335,136,000（脚本断言相等），`manifest_sha256` 相同。

**引用限制**：`BG_PE_BEHAVIORAL` 行为回放的周期数与记分板校验，不是门级、不是功耗；
200 MHz / 5 ns 只是周期→时间的换算。本次**没有**对 10×128 做综合或 OOC 布线，
不能据此声称任何阵列的时序已闭合。QK/PV 仍按「head 0 实测 × 15 头」折算。
[10×128 阵列对比原始报告](evidence/phaseq_array_10x128_48844ae/README.md)

### 10×128 + 128 B IA 窗口 + 双 ACC 快照的板级 200 MHz：一次布线收敛

`48844ae` 上跑 `v2/scripts/run_route.sh --registered-window-snapshot`，把 `v2_resident_registered`
顶层按 `P=10 C=128 K_MAX=768 ROW_DRAIN_LANES=64 IA_WINDOW_WRITE=1` + `V2_SOFT16_PLANE V2_ACC_SNAPSHOT`
布线，5 ns 下**一次收敛**（`stage.txt=complete`、退出码 0、100,617/100,617 布通、0 路由错误，
未触发 `--postroute-opt`）：

| 指标 | 10×128 快照（`48844ae`） | 8×256 快照（`a6c094b`） |
| --- | ---: | ---: |
| WNS | **+0.044** | +0.005 |
| setup / hold / 脉宽失败 | 0 / 0 / 0 | 0 / 0 / 0 |
| Slice LUT / FF | **51,907 / 79,631**（11.98 % / 9.19 %） | 74,627 / 117,277 |
| Block RAM Tile / DSP48E1 | **200 / 215** | 320 / 340 |
| `drain_q` 快照寄存器 | **20,480**（= P×C×16） | 32,768 |

相对 8×256 快照，LUT −30.4 %、FF −32.1 %、BRAM −37.5 %、DSP −36.8 %、可布网络 −31.6 %，
**WNS 反而 +0.039 ns**；下降比例与 PE 数 `2048 → 1280`（−37.5 %）一致。器件占用率极低
（LUT 12 % / FF 9 % / DSP 6 %），资源不是限制。

快照银行四向报告全 0 违例（setup 到/从银行 +0.279 / +1.838，hold +0.048 / +0.049），
`matched_drain_registers=20480` 匹配。时序演进：`opt +0.741` → `place +0.044`（hold 27,334）
→ `phys_opt +0.044`（hold 仍 27,334，**无效**）→ `route +0.044`（hold **0**）。
最差 setup 路径从 8×256 的「权重 BRAM 读出」换成 10×128 的「PE 阵列内部操作数分发」：
`digit_e1_reg[2]/C → u_mul_dsp/A[2]`，3.657 ns（逻辑 0.223 / 走线 3.434，**0 逻辑级**）——
TDM 折半后跨 pack 的 digit 分发成为新的关键路径。

**引用限制**：板级寄存顶层结果（含夹具 1,880 LUT / 6,057 FF），与裸核 OOC 不可互换引用；
8×256 的 LUT/FF/WNS 来自 `a6c094b` 同类板级夹具，BRAM/DSP 取自 soft16 8×256 基线；
WHS 恰为 0.000 ns 属边界通过，未做重跑重复性验证。
[10×128 板级快照原始报告](evidence/registered_snapshot_10x128_48844ae/README.md)

### 10×256 + 160 B IA 窗口 + 24-bit 解耦半区的板级 200 MHz：`serial` 与 `snapshot` 均收敛

`95193bd` 将 `HALF_BUFFERS` 的 `compute_bank` 扩为 24 bit（独立 `W_half` / `IA_half`）以支持无窗口上限的跨头 KV 驻留复用；首次 10×256 板级布线中 `serial` 通过（WNS `+0.025 ns`），`snapshot` 因 `u_mm_tile_ram_act → remaining_q`（5 级 10-token 归约，`−0.391 ns`）与 `drain_start → 40,960 drain_q` 组合扇出（120 条违例，`−0.157 ns`）未收敛。`af5acbf` 为 IA BRAM 开启硬核输出寄存级（两级零气泡预取）并将 `snapshot` 经核内寄存与 55 个 `2×24` 局部副本二级扇出后，两组均在 5.000 ns 下**一次布线收敛**（0 路由错误、0 DRC 错误、setup/hold/脉宽失败端点全 0）：

| 指标 | 10×256 `serial`（`af5acbf`） | 10×256 `snapshot`（`af5acbf`） |
| --- | ---: | ---: |
| WNS / WHS（ns） | **+0.099 / 0.000** | **+0.166 / 0.000** |
| 可布 / 已布通 | 136,974 / 136,974 | 178,273 / 178,273 |
| Slice LUT / FF | **72,466 / 100,425**（16.73 % / 11.59 %） | **91,166 / 141,506**（21.04 % / 16.33 %） |
| Block RAM Tile / DSP48E1 | **328 / 425**（22.31 % / 11.81 %） | **328 / 425**（22.31 % / 11.81 %） |
| `drain_q` 快照银行（40,960 FF） | — | setup to/from **+0.563 / +0.945**，hold **+0.047 / +0.047** |

同源码在 π₀.₅ Expert 单 block（合成 BG50、16 GB/s、968 前缀槽位、8 头 MQA 沿 `M=400` 跨头共享 KV）上的 42 组 VCS 记分板全部通过：KV `weight_bytes` 削减 **87.50 %**（`4,182,016 → 522,752 B`），`dense_l64` / `skip_l64` / `skip_l64_snapshot_reuse` 分别为 **2,378,378 / 1,326,666 / 1,119,834 拍**（200 MHz 下 `5.599 ms`、等效吞吐 **385.72 GOPS**、相对同口径 dense **2.1239×**）。

**引用限制**：时序与资源来自 VC709 板级寄存顶层 `v2_resident_registered`（含夹具逻辑，不含外部 DDR/真实 IO，不可与裸核 OOC 混用；`output` 组 WHS 为 `0.000 ns`）；π₀.₅ 吞吐来自 `BG_PE_BEHAVIORAL` 行为 RTL 回放的等效 dense GOPS。
[10×256 板级 200 MHz 原始报告](evidence/registered_window_10x256_af5acbf/README.md) · [π₀.₅ MQA 回放原始结果](evidence/pi05_bg50_mqa_10x256_af5acbf/README.md)

### 10×256 板级 200 MHz 真实采样 π₀.₅（`INT8 KV` 与 `INT4 KV`）门级 SAIF 功耗与 EDAP

在 `fb22ccb` 上基于上述两份 200 MHz 已布线收敛的 `10×256` 板级寄存顶层网表（`af5acbf`：`serial` 与 `snapshot`），用 Synopsys VCS 原生门级 SAIF（`$set_gate_level_monitoring("on")`）+ Vivado `report_power` 对真实推理抓取的 π₀.₅ Action Expert 单层样本（Block 9，`logical_macs = 1,073,561,600`，16 GB/s 片外输入预算，8 头 MQA 沿 `M=400` 共享单份 KV；真实 P=10 BG 跳零率：`qkv_proj 41.23%`、`qk 37.83%`、`pv 98.48%`、`o_proj 46.43%`、`gate_up_proj 41.13%`、`down_proj 65.46%`）完成了 **Round 1（原始 `INT8 KV`）** 与 **Round 2（Scheme A 按列对称 `INT4 KV`）** 全套门级验证与功耗评估。全部门级任务 `BW_PASS`，所有 Vivado 功耗报告均达 **`Design Nets Matched = 97%`（`Confidence = High`）**；50-tile `qkv_proj K=256` 上两前缀精确差分法对全量 SAIF 的能量误差仅 **`+0.0039%`–`+0.105%`**：

| KV 精度 | 配置 | 周期 / 延迟 (ms) | 等效吞吐 (GOPS) | 片外输入 (MB) | 核动态功耗 `u_dut` (W) | 核动态能耗 (mJ) / 能效 (GOPS/W) | 全片总能耗 (mJ) | 纯核 EDAP ($\text{J}\cdot\text{s}\cdot\text{Eq.LUT}$) | 纯核 $\text{EDAP}/N_{\text{MAC}}^2$ ($/\text{GMAC}^2$) |
| :---: | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **INT8** | `dense_l64` | 2,265,400 / 11.327 | 189.56 | 69.18 | 3.569 | 40.422 / 53.12 | 45.651 | 46.094 | 39.994 |
| **INT8** | `skip_l64` | 1,297,510 / 6.488 | 330.96 | 69.18 | 4.344 | 28.180 / 76.19 | 31.325 | 18.405 | 15.969 |
| **INT8** | `skip_l64_snapshot_reuse` | 1,036,983 / 5.185 | 414.11 | 14.19 | 4.734 | **24.545 / 87.48** | **26.937** | **15.192** | **13.181** |
| **INT4** | `dense_l64` | 1,883,000 / 9.415 | 228.05 | 57.91 | 3.623 | 34.110 / 62.95 | 38.463 | 32.331 | 28.052 |
| **INT4** | `skip_l64` | 1,086,502 / 5.433 | 395.24 | 57.91 | 4.449 | 24.169 / 88.84 | 26.813 | 13.218 | 11.469 |
| **INT4** | **`skip_l64_snapshot_reuse`** | **904,527 / 4.523** | **474.75** | **13.11** | 4.765 | **21.549 / 99.64** | **23.639** | **11.634** | **10.094** |

按 $\text{Area}_{\text{eq}} = \text{LUT} + 72 \times 425\text{ DSP}$（纯核 `u_dut`：`serial 100,673` vs `snapshot 119,373 Eq.LUT`；全片顶层：`103,066` vs `121,766 Eq.LUT`）计入 `drain_q` 40,960 FF 的面积与时钟负载代价后：
1. **原始 `INT8 KV`** 下，`skip_l64_snapshot_reuse` 相对 `dense_l64` 提速 **`2.185×`**、核动态能耗降 **39.28 %**、片外权重字节降 **85.70 %**，纯核归一化 $\text{EDAP}/N_{\text{MAC}}^2$ 从 `39.994` 降至 **`13.181` $/\text{GMAC}^2$（优 `3.034×`）**。
2. **注意力 KV 对称量化至 `INT4`（Scheme A）** 消除 `qk` 双趟串行与 `pv` 配对翻倍：`qk` 从 `230,955` 拍降至 `115,723` 拍（`1.996×`，能耗 `−51.74 %`，单算子归一化 EDAP `69.796 → 16.877`，优 `4.135×`），`pv` 从 `36,288` 拍降至 `19,064` 拍（`1.903×`，能耗 `−52.56 %`，归一化 EDAP `0.564 → 0.141`，优 `4.013×`）；整层推进至 **`4.523 ms`（相对 KV8 dense `2.505×`）**、**`99.64 GOPS/W`**，纯核归一化 $\text{EDAP}/N_{\text{MAC}}^2$ 达 **`10.094` $/\text{GMAC}^2$（相对 KV8 dense 降 74.76 %、优 `3.962×`；全片口径 `46.240 → 11.295`，优 `4.094×`）**。

**引用限制**：基于 VC709 板级寄存顶层 `v2_resident_registered` 200 MHz 布线网表实测（不含片外 DRAM 读写功耗与外部 IO pad，不可与裸核 OOC 或合成 `BG50` 混图）；`qk`/`pv` 使用样本包 `head 0` 复制为 8 个查询头共享单份 MQA KV；`INT4 KV` 为硬件周期/功耗/EDAP 评估，未包含端到端机器人策略精度回归。
[真实采样 π₀.₅ 门级功耗与 EDAP 原始归档](evidence/pi05_captured_power_10x256_fb22ccb/README.md)

## 对照仓库 RTL 规范

设计采用单时钟、同步高复位、单模块文件、具名参数与端口、双语文件头及 Author: wolf111108。SRAM、乘积载荷和指数表由所有权及有效位限定访问。两个 DSP48E1 wrapper 隔离器件原语和仿真模型。可综合核心中没有参数扫描、指令译码、异常状态和运行时错误检查；有效配置、命令互斥、bank 归属由外围遵守，验证环境检查这些前提。

端口的位序、复位边界、组合状态输出和 OOC 预算见 [接口合同](INTERFACE.md)。规范中的目标工艺结构推断和 STA 环节由 Vivado 报告验收。
