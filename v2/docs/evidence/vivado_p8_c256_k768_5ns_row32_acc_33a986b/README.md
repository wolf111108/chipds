# VC709 P8/C256/K768 5 ns 布局布线（row32 + ACC 列布局，`33a986b`）

EN: Raw Vivado reports for the row32 registered run with the ACC column placement
    switch. Routing now completes with no errors, but setup does not converge.
    Files are unedited tool output.
CN: 启用 ACC 列布局开关后的 row32 片内寄存器运行原始报告。布线已完整布通、无错误，
    但 setup 未收敛。文件为工具原始输出。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 布局修复 | **生效**：`adjacent_edges=1792`、`loc_mismatches=0`、`max_abs_dx=0`、`max_abs_dy=1` |
| 布线 | **完成**：165,306 / 165,306 网络全通，0 路由错误（上一版 `ed08666` 为零布通） |
| 时序 | **未通过**：WNS −2.567 ns（27,474 个 setup 失败端点），hold 通过 |

`stage.txt` 为 `routed_timing_failed`：`route.tcl` 在所有网络布通后，因 setup/hold/
脉宽仍有违例而记录该状态并返回非零。DCP 与全部报告均已保存。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@33a986b` |
| 顶层 | `v2_buffered_registered` |
| 参数 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=32 SHARED_WORDS=183552` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `sys_clk_p/n` 差分 5.000 ns，不确定性 0.200 ns（`vc709_registered.xdc`） |
| 布局开关 | `--acc-column-placement`（`v2/impl/acc_column_placement.tcl`） |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-24 22:14–22:45 |
| 命令 | `bash v2/scripts/run_route.sh --buffered-registered --row32 --acc-column-placement build/v2r-row32-acc 8 256 768 5.0` |

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果：网络数、路由错误、WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `config.txt`、`vc709_registered.xdc` | 工具版本、器件、参数、源码清单与解析后的约束原文 |
| `stage.txt` | 流程最终阶段 |
| `acc_adjacency_placed_summary.csv`、`acc_adjacency_physopt_summary.csv` | ACC 相邻约束的几何检查结果（布局后 / phys_opt 后） |
| `acc_placement_plan.csv` | 每颗 ACC DSP 的计划站点与时钟区域 |
| `route_status.rpt` | 可布与完整布通网络计数 |
| `opt_*`、`placed_*`、`physopt_*`、`routed_*` 的 `_util.rpt`/`_timing.rpt` | 各阶段资源与时序 |
| `placed_congestion.rpt` | 布局后拥塞窗口与各资源占比 |
| `routed_setup_{internal,input,output,through}.rpt` | 20 条最差 setup 路径分组 |
| `routed_hold_{internal,input,output,through}.rpt` | 20 条最差 hold 路径分组 |
| `routed_drc.rpt`、`routed_fanout.rpt`、`routed_hierarchy.rpt` | DRC、扇出、层级 |
| `synth_bram.csv`、`routed_bram.csv` | 整核与 `u_shared_loader` 的 BRAM 计数 |
| `synth_hierarchy.rpt` | 综合后逐模块资源 |
| `vivado.log` | 完整工具日志（原文件） |

布线后检查点 `<top>_routed.dcp` 与 `_physopt.dcp` 未提交（各约 66 MiB），可按上表
命令重跑生成。

## 原文摘要（不作为结论替代）

`summary.csv`：

```
8,256,768,5.000,2388,165306,0,-2.567,-16364.851,27474,0.0,0.0,0,1.732,0
```

`acc_adjacency_physopt_summary.csv`：

```
stage,edges,same_x_edges,adjacent_edges,adjacent_percent,max_abs_dx,max_abs_dy,planned_cells,loc_mismatches
physopt,1792,1792,1792,100.000,0,1,2048,0
```

`route_status.rpt`：`# of routable nets` 与 `# of fully routed nets` 同为 165,306，
`# of nets with routing errors` 为 0。

各阶段时序（`Design Timing Summary`）：

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.733 | 0.000 | 0 | −0.254 | 113,118 | 1.732 |
| `placed_timing.rpt` | −2.881 | −10,632.017 | 11,545 | −0.446 | 19,648 | 1.732 |
| `physopt_timing.rpt` | −2.429 | −10,226.503 | 11,441 | −0.446 | 19,648 | 1.732 |
| `routed_timing.rpt` | **−2.567** | −16,364.851 | **27,474** | **0.000** | **0** | 1.732 |

分组违例计数（`grep -c 'Slack (VIOLATED)'`）：

| 报告 | 条数 | 首条 slack |
| --- | ---: | ---: |
| `routed_setup_internal.rpt` | 20 | −2.185 |
| `routed_setup_input.rpt` | 20 | −2.567 |
| `routed_setup_output.rpt` | 20 | −0.626 |
| `routed_setup_through.rpt` | 0 | +0.071 |
| `routed_hold_internal.rpt` | 0 | +0.048 |
| `routed_hold_input.rpt` | 0 | +0.050 |
| `routed_hold_output.rpt` | 0 | +0.000 |
| `routed_hold_through.rpt` | 0 | +0.139 |

最差内部 setup 路径：

```
Source:      u_dut/u_core/g_row_drain.u_row_drain/issuing_q_reg/C
Destination: u_dut/u_core/u_v2_pe_array/g_pair[0].g_pack[0].u_cluster/
             g_row_acc[1].g_col_acc[0].u_acc/u_acc_dsp/OPMODE[1]
数据路径 6.224 ns = 逻辑 0.345 ns（2 级：LUT3、LUT4）+ 布线 5.879 ns（94.5%）
时钟偏斜 +0.843 ns
```

`placed_congestion.rpt`（最高 5 级）：

| 方向 | 级别 | 拥塞 | 窗口 | 主体单元 | RAMB |
| --- | ---: | ---: | --- | --- | ---: |
| North | 5 | 102% | `CLBLM_L_X72Y205` – `CLBLM_R_X103Y236` | `u_v2_pe_array` 42% | 85% |
| East | 4 | 113% | `CLBLL_R_X61Y235` – `CLBLM_L_X76Y250` | `g_row_drain.u_row_drain` 53% | 100% |
| South | 2 | 112% | `CLBLM_L_X86Y247` – `CLBLM_R_X89Y250` | `g_row_drain.u_row_drain` 47% | 100% |
| West | 1 | 119% | `CLBLM_R_X69Y242` – `CLBLM_L_X70Y243` | `g_row_drain.u_row_drain` 65% | — |

`routed_util.rpt`：Slice LUT 42,238（9.75%）、Slice Register 64,913（7.49%）、
Block RAM Tile 749（50.95%）、DSP48E1 2,388（66.33%，其中 2,048 个为受约束的固定
站点）。

## 与前后两轮的对照

| 指标 | `fb080fe`（scalar 排出） | `ed08666`（row32，无 ACC 约束） | `33a986b`（row32 + ACC 列布局） |
| --- | ---: | ---: | ---: |
| 可布网络 | 151,652 | 165,424 | 165,306 |
| 布通 | 全通 | **0 条**（拥塞中止） | **全通** |
| WNS | +0.009 | 未产生 | **−2.567** |
| setup 失败 | 0 | 未产生 | 27,474 |
| WHS | 0.000 | 未产生 | 0.000 |
| hold 失败 | 0 | 未产生 | 0 |
| Slice FF | 45,728 | 65,032 | 64,913 |

ACC 相邻约束消除了拥挤阻塞，使布线重新可解，同时 hold 全部通过；但代价是
`u_row_drain` 的控制扇出到 PE 阵列内 DSP 的 `OPMODE` 形成 5.879 ns 的跨区布线，
setup 差距因此扩大到 −2.567 ns。

## 相关目录

- `../phasep_row32_bg50_33a986b/` — 同源码的 50% 派生输入回放（功能与周期）
- `../vivado_p8_c256_k768_5ns_row32_ed08666/` — 未加 ACC 约束的失败记录（零布通）
- `../vivado_p8_c256_k768_5ns_registered_fb080fe/`、`../vivado_p8_c256_k768_5ns_physopt_fb080fe/`
  — scalar 排出通路，5 ns 已通过
