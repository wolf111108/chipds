# VC709 P8/C256/K768 5 ns 布局布线（row32，lane 连续通道映射，`1722bbf`）

EN: Raw Vivado reports for the row32 registered run after each drain lane was
    remapped to a contiguous block of output channels. Routing completes with no
    errors, setup improves by 0.69 ns, and the remaining internal violators all
    belong to one drain lane. Files are unedited tool output.
CN: 每个排空 lane 改为负责一段连续输出通道之后的 row32 片内寄存器运行原始报告。
    布线全通，setup 再改善 0.69 ns，内部 setup 的剩余违例全部来自同一个排空 lane。
    文件为工具原始输出。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 布线 | **完成**：166,304 / 166,304 网络全通，0 路由错误 |
| setup | **未通过**：WNS −0.597 ns，247 个失败端点 |
| hold | **通过**：WHS 0.000 ns，0 个失败端点 |
| 脉冲宽度 | **通过**：WPWS +1.732 ns，0 个失败端点 |
| 相对上一版 | WNS 从 −1.288 改善 0.691 ns，setup 失败端点从 5,579 降到 247（−95.6%） |
| 布局阶段 | setup 失败端点从 1,365 降到 **47**（−96.6%） |

`stage.txt` 为 `routed_timing_failed`：所有网络布通后，`route.tcl` 因 setup 仍有违例
记录该状态并返回非零。DCP 与全部报告均已保存。

**剩余违例只属于两条路径族**：内部 setup 的前 20 条全是 `g_row_drain.u_row_drain/g_lane[12]` 的 `sum_q_reg`（−0.597 至 −0.371），原因是 `lane 12` 负责的通道 96–103 恰好横跨底行 ACC 站点的两条纵向分带（col 99→100 处 Y 从 191 跳到 11）；其余 31 个 lane 的站点跨度都很小，没有进入最差列表。另一组是夹具复位/控制分发（−0.108 至 −0.019）。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@1722bbf` |
| 顶层 | `v2_buffered_registered` |
| 参数 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=32 SHARED_WORDS=183552` |
| 通道映射 | lane j 负责通道 `8*j` 至 `8*j+7`（`channels_per_lane=8`） |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `sys_clk_p/n` 差分 5.000 ns，不确定性 0.200 ns（`vc709_registered.xdc`） |
| 布局开关 | `--acc-column-placement`（`v2/impl/acc_column_placement.tcl`） |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-25 00:12:45–00:35:37；`route_design` elapsed 8 分 22 秒 |
| 命令 | `bash v2/scripts/run_route.sh --buffered-registered --row32 --acc-column-placement build/v2r-row32-lane 8 256 768 5.0` |

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果：网络数、路由错误、WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `config.txt`、`vc709_registered.xdc` | 工具版本、器件、参数、源码清单与解析后的约束原文 |
| `stage.txt` | 流程最终阶段 |
| `physopt_acc_shift_controls.csv` | 逐列列出驱动移位使能的触发器、站点、ACC 时钟区域，以及该触发器是否位于 ACC 时钟区域内 |
| `acc_adjacency_placed_summary.csv`、`acc_adjacency_physopt_summary.csv` | ACC 相邻约束的几何检查 |
| `acc_adjacency_placed.csv`、`acc_adjacency_physopt.csv` | 逐条行间连接的实测站点距离 |
| `acc_placement_plan.csv` | 每颗 ACC DSP 的计划站点与时钟区域（2,048 行） |
| `route_status.rpt` | 可布与完整布通网络计数 |
| `opt_*`、`placed_*`、`physopt_*`、`routed_*` 的 `_util.rpt`/`_timing.rpt` | 各阶段资源与时序 |
| `placed_congestion.rpt` | 布局后拥塞窗口与各资源占比 |
| `routed_setup_{internal,input,output,through}.rpt` | 20 条最差 setup 路径分组 |
| `routed_hold_{internal,input,output,through}.rpt` | 20 条最差 hold 路径分组 |
| `routed_drc.rpt`、`routed_fanout.rpt`、`routed_hierarchy.rpt` | DRC、扇出、层级 |
| `synth_bram.csv`、`routed_bram.csv` | 整核与 `u_shared_loader` 的 BRAM 计数 |
| `vivado.log` | 完整工具日志（原文件） |

布线后检查点未提交（`v2_buffered_registered_routed.dcp` 与 `_physopt.dcp`，各约 54 与
72 MiB）。

## 原文摘要（不作为结论替代）

`summary.csv`：

```
8,256,768,5.000,2388,166304,0,-0.597,-26.058,247,0.0,0.0,0,1.732,0
```

`route_status.rpt`：`# of routable nets` 与 `# of fully routed nets` 同为 166,304，
`# of nets with routing errors` 为 0。

各阶段时序：

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.733 | 0.000 | 0 | −0.254 | 114,440 | 1.732 |
| `placed_timing.rpt` | −0.952 | −29.191 | **47** | −0.435 | 20,934 | 1.732 |
| `physopt_timing.rpt` | −0.952 | −29.101 | 47 | −0.435 | 20,934 | 1.732 |
| `routed_timing.rpt` | **−0.597** | −26.058 | **247** | **0.000** | **0** | 1.732 |

分组违例计数：

| 报告 | 条数 | 首条 slack | 首条目的端 |
| --- | ---: | ---: | --- |
| `routed_setup_internal.rpt` | 20 | **−0.597** | `g_lane[12].sum_q_reg[5]/D` |
| `routed_setup_input.rpt` | 20 | −0.108 | `g_pack[135].u_cluster/clear_e5_reg/S` |
| `routed_setup_output.rpt` | 0 | +0.937 | — |
| `routed_setup_through.rpt` | 0 | +1.615 | — |
| `routed_hold_internal.rpt` | 0 | +0.049 | — |
| `routed_hold_input.rpt` | 0 | +0.064 | — |
| `routed_hold_output.rpt` | 0 | +0.000 | — |
| `routed_hold_through.rpt` | 0 | +0.207 | — |

最差内部 setup 路径：

```
Source:      u_v2_pe_array/g_pair[3].g_pack[102].u_cluster/g_row_acc[1]/
             g_col_acc[0]/u_acc/u_acc_dsp/CLK   (DSP48_X9Y8)
Destination: u_core/g_row_drain.u_row_drain/g_lane[12].sum_q_reg[5]/D   (SLICE_X96Y268)
数据路径 4.560 ns = 逻辑 0.508 ns（2 级：LUT6、MUXF7）+ 布线 4.052 ns（88.9%）
时钟偏斜 −0.878 ns（源 SCD 5.226、目的 DCD 4.062、CPR 0.286）
```

`routed_setup_internal.rpt` 的 20 条违例目的端全部是 `g_lane[12].sum_q_reg[*]`，
没有任何其他 lane，slack 从 −0.597 递减到 −0.371。`routed_setup_input.rpt` 的 20 条
目的端全部是 `launch_q_reg[rst]` 驱动的各 cluster `clear_e5_reg/S` 与
`valid_e5_reg/R`（寄存器夹具的复位/控制分发），slack 从 −0.108 递减到 −0.019；该组
已被 `DONT_TOUCH` 固定，未参与复制与重定时。`Intra Clock Table` 显示 247 个失败端点
全部位于 `core_clk` 域内，无跨时钟组。

## lane 映射的物理效果（本次计算，源自 `acc_placement_plan.csv`）

`--acc-column-placement` 把同一输出通道的 8 个 ACC 放在同一 DSP 列的 Y 连续站点
（如 col 0 → `DSP48_X0Y1..Y8`）。因此"lane 负责哪 8 个通道"直接决定该 lane 的
64 颗 ACC 覆盖多大物理范围。

| 映射 | 每 lane ACC 的 X 跨度 | 每 lane ACC 的 Y 跨度 | 32 路 Y 跨度中位数 |
| --- | --- | --- | ---: |
| `874716a` 交错（col = lane + 32·g） | 平均 12.4，最大 17 | 平均 173.2，最大 197 | 167 |
| `1722bbf` 连续（col = 8·lane + g） | 平均 6.5，最大 10 | 平均 30.4，最大 197 | 22 |

连续映射把每 lane 的站点跨度收窄一个数量级，这是布局阶段失败端点从 1,365 降到 47
的原因。但底行 ACC 站点有**两条纵向分带**，切换点在 col 99→100（Y 从 191 跳到 11）：

| lane | 负责通道 | Y 范围 | Y 跨度 |
| ---: | --- | --- | ---: |
| 12 | 96–103 | Y1..Y198 | **197**（唯一跨界） |
| 24 | 192–199 | Y101..Y138 | 37 |
| 22 | 176–183 | Y81..Y118 | 37 |
| 18 | 144–151 | Y41..Y78 | 37 |
| 16 | 128–135 | Y21..Y58 | 37 |
| 14 | 112–119 | Y1..Y38 | 37 |

lane 12 是 32 路中唯一横跨分带的 lane，跨度是第二名的 5.3 倍，也是内部 setup 最差
20 条路径的唯一来源。上一版（交错映射）最差的是 lane 16，说明重排确实把违例从"普遍
分布"收敛到了"单点结构问题"。

`physopt_acc_shift_controls.csv` 汇总（256 行，每行 8 个 ACC 引脚，唯一驱动触发器
256 个）：

| 项 | 值 |
| --- | --- |
| 行数 / 列数 | 256 / 256 |
| `acc_pins` | 全部 8 |
| 唯一 `driver_ff` | 256（每列一个） |
| `ff_in_acc_region` | 1：88 列；0：168 列 |

ACC 相邻约束的几何检查通过：`acc_adjacency_physopt_summary.csv` 记录
`edges=1792`、`same_x_edges=1792`、`adjacent_edges=1792`、`adjacent_percent=100.000`、
`max_abs_dx=0`、`max_abs_dy=1`、`planned_cells=2048`、`loc_mismatches=0`；
`placed` 阶段完全相同。

`routed_util.rpt`：

| 资源 | 用量 | 占比 |
| --- | ---: | ---: |
| Slice LUT | 42,550 | 9.82% |
| Slice Register | 65,407 | 7.55% |
| Block RAM Tile | 749 | 50.95% |
| DSP48E1 | 2,388（2,048 固定站点） | 66.33% |
| F7 / F8 Mux | 1,216 / 32 | 0.56% / 0.03% |

## 五代对照

| 指标 | `fb080fe` scalar | `ed08666` row32 | `33a986b` + ACC 列布局 | `874716a` + 移位控制寄存器 | `1722bbf` + lane 连续映射 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 可布网络 | 151,652 | 165,424 | 165,306 | 166,402 | 166,304 |
| 布通 | 全通 | **0 条**（拥塞中止） | 全通 | 全通 | 全通 |
| opt WNS / 失败 | — | +0.733 / 0 | +0.733 / 0 | +0.733 / 0 | +0.733 / 0 |
| placed WNS / 失败 | — | −1.262 / 10,730 | −2.881 / 11,545 | −1.517 / 1,365 | **−0.952 / 47** |
| routed WNS | +0.009 | 未产生 | −2.567 | −1.288 | **−0.597** |
| routed setup 失败 | 0 | 未产生 | 27,474 | 5,579 | **247** |
| WHS | 0.000 | 未产生 | 0.000 | 0.000 | 0.000 |
| hold 失败 | 0 | 未产生 | 0 | 0 | 0 |
| Slice FF | 45,728 | 65,032 | 64,913 | 65,594 | 65,407 |

## 相关目录

- `../phasep_row32_bg50_1722bbf/` — 同源码的 50% 派生输入回放（数值与上一版相同）
- `../vivado_p8_c256_k768_5ns_row32_shift_874716a/` — 上一版布线（WNS −1.288）
- `../vivado_p8_c256_k768_5ns_row32_acc_33a986b/` — ACC 列布局首版（WNS −2.567）
- `../vivado_p8_c256_k768_5ns_row32_ed08666/` — 加 ACC 约束前的失败记录（零布通）
- `../vivado_p8_c256_k768_5ns_physopt_fb080fe/` — scalar 排出通路，5 ns 已通过
