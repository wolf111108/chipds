# VC709 P8/C256/K768 5 ns 布局布线（row32，移位控制寄存器化，`874716a`）

EN: Raw Vivado reports for the row32 registered run after the per-column shift
    control registers were added. Routing completes with no errors and setup
    improves by 1.28 ns, but 5 ns is still not met. Files are unedited tool
    output.
CN: 每列移位控制寄存器化之后的 row32 片内寄存器运行原始报告。布线全通，setup 改善
    1.28 ns，但 5 ns 仍未收敛。文件为工具原始输出。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 布线 | **完成**：166,402 / 166,402 网络全通，0 路由错误 |
| setup | **未通过**：WNS −1.288 ns，5,579 个失败端点 |
| hold | **通过**：WHS 0.000 ns，0 个失败端点 |
| 脉冲宽度 | **通过**：WPWS +1.732 ns，0 个失败端点 |
| 相对上一版 | WNS 从 −2.567 改善 1.279 ns，setup 失败端点从 27,474 降到 5,579（−80%） |

`stage.txt` 为 `routed_timing_failed`：所有网络布通后，`route.tcl` 因 setup 仍有违例
记录该状态并返回非零。DCP 与全部报告均已保存。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@874716a` |
| 顶层 | `v2_buffered_registered` |
| 参数 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=32 SHARED_WORDS=183552` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `sys_clk_p/n` 差分 5.000 ns，不确定性 0.200 ns（`vc709_registered.xdc`） |
| 布局开关 | `--acc-column-placement`（`v2/impl/acc_column_placement.tcl`） |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-24 23:15–23:30；`route_design` elapsed 14 分 43 秒 |
| 命令 | `bash v2/scripts/run_route.sh --buffered-registered --row32 --acc-column-placement build/v2r-row32-shift 8 256 768 5.0` |

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果：网络数、路由错误、WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `config.txt`、`vc709_registered.xdc` | 工具版本、器件、参数、源码清单与解析后的约束原文 |
| `stage.txt` | 流程最终阶段 |
| **`physopt_acc_shift_controls.csv`** | 逐列列出驱动移位使能的触发器、站点、ACC 时钟区域，以及该触发器是否位于 ACC 时钟区域内 |
| `acc_adjacency_placed_summary.csv`、`acc_adjacency_physopt_summary.csv` | ACC 相邻约束的几何检查 |
| `acc_placement_plan.csv` | 每颗 ACC DSP 的计划站点与时钟区域 |
| `route_status.rpt` | 可布与完整布通网络计数 |
| `opt_*`、`placed_*`、`physopt_*`、`routed_*` 的 `_util.rpt`/`_timing.rpt` | 各阶段资源与时序 |
| `placed_congestion.rpt` | 布局后拥塞窗口与各资源占比 |
| `routed_setup_{internal,input,output,through}.rpt` | 20 条最差 setup 路径分组 |
| `routed_hold_{internal,input,output,through}.rpt` | 20 条最差 hold 路径分组 |
| `routed_drc.rpt`、`routed_fanout.rpt`、`routed_hierarchy.rpt` | DRC、扇出、层级 |
| `synth_bram.csv`、`routed_bram.csv` | 整核与 `u_shared_loader` 的 BRAM 计数 |
| `vivado.log` | 完整工具日志（原文件） |

布线后检查点未提交（`v2_buffered_registered_routed.dcp` 与 `_physopt.dcp`，各约 66 MiB）。

## 原文摘要（不作为结论替代）

`summary.csv`：

```
8,256,768,5.000,2388,166402,0,-1.288,-1932.28,5579,0.0,0.0,0,1.732,0
```

`route_status.rpt`：`# of routable nets` 与 `# of fully routed nets` 同为 166,402，
`# of nets with routing errors` 为 0。

各阶段时序：

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.733 | 0.000 | 0 | −0.254 | 114,440 | 1.732 |
| `placed_timing.rpt` | −1.517 | −758.195 | 1,365 | −0.447 | 20,232 | 1.732 |
| `physopt_timing.rpt` | −1.509 | −758.124 | 1,365 | −0.447 | 20,232 | 1.732 |
| `routed_timing.rpt` | **−1.288** | −1,932.280 | **5,579** | **0.000** | **0** | 1.732 |

分组违例计数：

| 报告 | 条数 | 首条 slack |
| --- | ---: | ---: |
| `routed_setup_internal.rpt` | 20 | **−1.288** |
| `routed_setup_input.rpt` | 20 | −0.822 |
| `routed_setup_output.rpt` | 4 | −0.048 |
| `routed_setup_through.rpt` | 0 | +1.782 |
| `routed_hold_internal.rpt` | 0 | +0.048 |
| `routed_hold_input.rpt` | 0 | +0.059 |
| `routed_hold_output.rpt` | 0 | +0.000 |
| `routed_hold_through.rpt` | 0 | +0.298 |

最差内部 setup 路径（与上一版方向相反，是 ACC 读回）：

```
Source:      u_v2_pe_array/g_pair[3].g_pack[111].u_cluster/g_row_acc[1]/
             g_col_acc[1]/u_acc/u_acc_dsp/CLK
Destination: u_core/g_row_drain.u_row_drain/g_lane[16].sum_q_reg[25]/D
数据路径 5.078 ns = 逻辑 0.506 ns（2 级：LUT6、MUXF7）+ 布线 4.572 ns（90.0%）
时钟偏斜 −1.051 ns（源 SCD 5.423、目的 DCD 4.073）
```

上一版的最差路径（`u_row_drain/issuing_q_reg → u_acc_dsp/OPMODE[1]`，−2.185 ns）
已不在前 20 条中，说明控制高扇出确实被切断。

`physopt_acc_shift_controls.csv` 汇总（本次计算，源自该 CSV 的 256 行）：

| 项 | 值 |
| --- | --- |
| 行数 / 列数 | 256 / 256 |
| `acc_pins` | 全部 8 |
| 唯一 `driver_ff` | 256（每列一个） |
| `ff_in_acc_region` | 1：109 列；0：147 列 |

即结构上每列独立驱动 8 个 ACC，扇出由 256 降到 8；但 147 列的控制触发器不落在其
ACC 所在的时钟区域，剩余违例的一部分可能来自这段跨区距离。

`routed_util.rpt`：Slice LUT 42,558（9.82%）、Slice Register 65,594（7.57%）、
Block RAM Tile 749（50.95%）、DSP48E1 2,388（66.33%，其中 2,048 个受固定站点约束）。

## 三代对照

| 指标 | `fb080fe` scalar | `ed08666` row32 | `33a986b` + ACC 列布局 | `874716a` + 移位控制寄存器 |
| --- | ---: | ---: | ---: | ---: |
| 可布网络 | 151,652 | 165,424 | 165,306 | 166,402 |
| 布通 | 全通 | **0 条**（拥塞中止） | 全通 | 全通 |
| WNS | +0.009 | 未产生 | −2.567 | **−1.288** |
| setup 失败 | 0 | 未产生 | 27,474 | **5,579** |
| WHS | 0.000 | 未产生 | 0.000 | 0.000 |
| hold 失败 | 0 | 未产生 | 0 | 0 |
| Slice FF | 45,728 | 65,032 | 64,913 | 65,594 |

## 相关目录

- `../phasep_row32_bg50_874716a/` — 同源码的 50% 派生输入回放（数值与上一版相同）
- `../vivado_p8_c256_k768_5ns_row32_acc_33a986b/` — 上一版布线（WNS −2.567）
- `../vivado_p8_c256_k768_5ns_row32_ed08666/` — 加 ACC 约束前的失败记录（零布通）
- `../vivado_p8_c256_k768_5ns_registered_fb080fe/`、`../vivado_p8_c256_k768_5ns_physopt_fb080fe/`
  — scalar 排出通路，5 ns 已通过
