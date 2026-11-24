# VC709 P8/C256/K768 5 ns 布局布线（row32，serpentine 站点顺序，`908528d`）

EN: Raw Vivado reports for the row32 registered run after the logical-column to
    DSP-stack assignment was reordered. Routing completes with no errors and the
    5 ns constraint passes: setup WNS +0.005 ns, hold 0.000 ns, pulse width
    +1.732 ns, zero failing endpoints in every group. Files are unedited tool
    output.
CN: 逻辑列到 DSP 栈的分配顺序改为 serpentine 之后的 row32 片内寄存器运行原始报告。
    布线全通，5 ns 约束通过：setup WNS +0.005 ns、hold 0.000 ns、脉宽 +1.732 ns，
    八组报告的违例端点均为 0。文件为工具原始输出。

## 结论先行

| 项 | 结果 |
| --- | --- |
| 布线 | **完成**：166,297 / 166,297 网络全通，0 路由错误 |
| setup | **通过**：WNS **+0.005 ns**，TNS 0.000，**0 个失败端点** |
| hold | **通过**：WHS 0.000 ns，THS 0.000，0 个失败端点 |
| 脉冲宽度 | **通过**：WPWS +1.732 ns，0 个失败端点 |
| `stage.txt` | `complete`（首次不是 `routed_timing_failed`） |
| `routed_setup_endpoints.tsv` | 只有表头，没有任何负 setup 端点 |
| 相对上一版 | WNS 从 −0.597 改善 0.602 ns，setup 失败端点从 247 降到 **0** |
| 布局阶段 | 布局后即收敛：`placed_timing.rpt` 为 +0.043 ns / 0 个失败端点（上一版 −0.952 / 47） |

**row32 的 200 MHz 物理验收在本版取得。** 此前所有 row32 布线都在 setup 上欠收敛；
scalar 排出通路（`fb080fe`）曾以 +0.009 ns 通过，本次是行并行排出通路第一次达到
5 ns。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@908528d` |
| 顶层 | `v2_buffered_registered` |
| 参数 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=32 SHARED_WORDS=183552` |
| 通道映射 | lane j 负责通道 `8*j` 至 `8*j+7`（`channels_per_lane=8`） |
| 站点顺序 | `acc_stack_order=serpentine_after_quantiles`（`config.txt` 原文） |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `sys_clk_p/n` 差分 5.000 ns，不确定性 0.200 ns（`vc709_registered.xdc`） |
| 布局开关 | `--acc-column-placement`（`v2/impl/acc_column_placement.tcl`） |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-25 00:57:18–01:19:38；`route_design` elapsed 7 分 45 秒 |
| 命令 | `bash v2/scripts/run_route.sh --buffered-registered --row32 --acc-column-placement build/v2r-row32-serpentine 8 256 768 5.0` |

`config.txt` 的 `impl_scripts` 记录本版新增的 `v2/impl/setup_endpoints.tcl` 已被流程
调用；`acc_stack_order=serpentine_after_quantiles` 是本版特有的站点顺序标记。

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果：网络数、路由错误、WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `config.txt`、`vc709_registered.xdc` | 工具版本、器件、参数、源码清单、站点顺序标记与解析后的约束原文 |
| `stage.txt` | 流程最终阶段（`complete`） |
| **`routed_setup_endpoints.tsv`** | 每个负 setup 端点的 slack、起点、终点；本版只有表头 |
| `acc_placement_plan.csv` | 每颗 ACC DSP 的计划站点与时钟区域（2,048 行） |
| `acc_adjacency_placed_summary.csv`、`acc_adjacency_physopt_summary.csv` | ACC 相邻约束的几何检查 |
| `physopt_acc_shift_controls.csv` | 逐列列出驱动移位使能的触发器、站点、ACC 时钟区域，以及该触发器是否位于 ACC 时钟区域内 |
| `route_status.rpt` | 可布与完整布通网络计数 |
| `opt_*`、`placed_*`、`physopt_*`、`routed_*` 的 `_util.rpt`/`_timing.rpt` | 各阶段资源与时序 |
| `placed_congestion.rpt` | 布局后拥塞窗口与各资源占比 |
| `routed_setup_{internal,input,output,through}.rpt` | 20 条最差 setup 路径分组 |
| `routed_hold_{internal,input,output,through}.rpt` | 20 条最差 hold 路径分组 |
| `routed_drc.rpt`、`routed_fanout.rpt`、`routed_hierarchy.rpt` | DRC、扇出、层级 |
| `synth_bram.csv`、`routed_bram.csv` | 整核与 `u_shared_loader` 的 BRAM 计数 |
| `vivado.log` | 完整工具日志（原文件） |

布线后检查点未提交（`v2_buffered_registered_routed.dcp` 75.5 MB 与
`_physopt.dcp` 57.1 MB）。

## 原文摘要（不作为结论替代）

`summary.csv`：

```
8,256,768,5.000,2388,166297,0,0.005,0.0,0,0.0,0.0,0,1.732,0
```

`route_status.rpt`：`# of routable nets` 与 `# of fully routed nets` 同为 166,297，
`# of nets with routing errors` 为 0。

`routed_setup_endpoints.tsv` 全文：

```
slack_ns        startpoint      endpoint
```

即布线后不存在任何 slack 为负的 setup 端点，无需区分底行读出与同步复位两类。

各阶段时序：

| 阶段 | WNS | TNS | setup 失败 | WHS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.733 | 0.000 | 0 | −0.254 | 114,440 | 1.732 |
| `placed_timing.rpt` | **+0.043** | 0.000 | **0** | −0.424 | 17,261 | 1.732 |
| `physopt_timing.rpt` | +0.043 | 0.000 | 0 | −0.424 | 17,261 | 1.732 |
| `routed_timing.rpt` | **+0.005** | 0.000 | **0** | **0.000** | **0** | 1.732 |

关键点是 **setup 在布局阶段就已收敛**（+0.043 / 0 个失败端点），布线只消耗 0.038 ns。
上一版布局是 −0.952 / 47、布线恶化到 −0.597 / 247，本版反过来：布局给足裕量后布线
不再产生新违例。`placed`/`physopt` 的 hold 违例（17,261）由布线期 hold fixing 消除，
与上一版（20,934）同样是正常中间状态，`routed_hold_*` 四组首条 slack 分别为
+0.049 / +0.056 / +0.000 / +0.165。

分组违例计数：

| 报告 | 条数 | 首条 slack |
| --- | ---: | ---: |
| `routed_setup_internal.rpt` | **0** | +0.005 |
| `routed_setup_input.rpt` | **0** | +0.204 |
| `routed_setup_output.rpt` | **0** | +0.863 |
| `routed_setup_through.rpt` | **0** | +1.347 |
| `routed_hold_internal.rpt` | **0** | +0.049 |
| `routed_hold_input.rpt` | **0** | +0.056 |
| `routed_hold_output.rpt` | **0** | +0.000 |
| `routed_hold_through.rpt` | **0** | +0.165 |

`Intra Clock Table` 显示全部 333,402 个端点位于 `core_clk` 域内，WNS +0.005、
WHS 0.000、WPWS +1.732，`Inter Clock Table` 与 `Other Path Groups Table` 为空。

最差内部 setup 路径已经与排空通路无关，回到共享操作数 BRAM 的读出：

```
Source:      u_core/u_mm_tile_frontend/g_lane[10].g_present.u_mm_tile_ram_act/
             memory_reg/CLKARDCLK   (RAMB36E1)
Destination: u_core/u_mm_tile_frontend/remaining_q_reg[10]/D   (FDRE)
数据路径 4.700 ns = 逻辑 2.077 ns（4 级：LUT4 + 3×LUT6）+ 布线 2.623 ns（55.8%）
时钟偏斜 −0.126 ns（源 SCD 4.744、目的 DCD 4.244、CPR 0.374）
```

上一版的两条失败路径族（`u_acc_dsp/CLK → g_lane[12].sum_q_reg` 与夹具复位到
`clear_e5_reg/S`）都已不在最差列表中。剩余裕量 0.005 ns 落在首版（`45a5fc9`）就存在
的那条前端路径上，说明排空/ACC/lane 相关的距离问题已经全部消除。

## 站点顺序的物理效果（本次计算，源自两次运行的 `acc_placement_plan.csv`）

`acc_column_placement.tcl` 先按原分位点选出要放置 ACC 的 DSP 栈，再按时钟区域分配
逻辑列：`X0` 带从 Y0 走到 Y9，进入 `X1` 后从 Y9 走回 Y0，各区域内部保留原有站点
顺序，已有 LOC 的列沿用其站点。这样通道 99 与 100 从 `X0Y9` 直接接到 `X1Y9`，
不再跨整个分带。

只取第 7 行（底行，排空读出的那一行）的 DSP Y 坐标，统计每个 lane 负责的 8 个通道：

| 项 | `1722bbf` 顺序分配 | `908528d` serpentine |
| --- | ---: | ---: |
| lane 12 底行 Y 跨度 | **190**（全程跨带） | **10** |
| 32 路最大底行 Y 跨度 | 190（lane 12） | **30**（lane 30） |
| 32 路底行 Y 跨度中位数 | 15 | 15 |
| 全部 8 行合计的最大跨度 | 197（lane 12） | 37（lane 30） |
| 全部 8 行合计的 lane 12 跨度 | 197 | 17 |

与提交说明的 190→10、190→30 逐项一致。底行中位数保持 15，说明改动只削掉异常值，没
有破坏其余 lane 的局部性。

ACC 相邻约束在两个阶段都完好：

| 阶段 | `edges` | `same_x_edges` | `adjacent_edges` | `adjacent_percent` | `max_abs_dx` | `max_abs_dy` | `planned_cells` | `loc_mismatches` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `placed` | 1792 | 1792 | 1792 | 100.000 | 0 | 1 | 2048 | 0 |
| `physopt` | 1792 | 1792 | 1792 | 100.000 | 0 | 1 | 2048 | 0 |

`physopt_acc_shift_controls.csv`：256 列各有一个唯一驱动触发器、每列 8 个 ACC 引脚；
其中 49 列的触发器位于其 ACC 的时钟区域内，207 列不在（上一版为 88 / 168）。该比值
随站点顺序变化，但本版已无相关违例。

## 资源

| 资源 | 用量 | 占比 |
| --- | ---: | ---: |
| Slice LUT | 42,556 | 9.82 % |
| Slice Register | 65,464 | 7.56 % |
| Block RAM Tile | 749 | 50.95 % |
| DSP48E1 | 2,388（2,048 固定站点） | 66.33 % |
| F7 / F8 Mux | 1,216 / 32 | 0.56 % / 0.03 % |

各阶段耗时：`opt_design` 1 分 14 秒、`place_design` 4 分 56 秒、`phys_opt_design`
0 分 15 秒、`route_design` 7 分 45 秒，会话总计 22 分 20 秒。

## 六代对照

| 指标 | `fb080fe` scalar | `ed08666` row32 | `33a986b` + ACC 列布局 | `874716a` + 移位控制寄存器 | `1722bbf` + lane 连续映射 | `908528d` + serpentine |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 可布网络 | 151,652 | 165,424 | 165,306 | 166,402 | 166,304 | 166,297 |
| 布通 | 全通 | **0 条**（拥塞中止） | 全通 | 全通 | 全通 | 全通 |
| opt WNS / 失败 | — | +0.733 / 0 | +0.733 / 0 | +0.733 / 0 | +0.733 / 0 | +0.733 / 0 |
| placed WNS / 失败 | — | −1.262 / 10,730 | −2.881 / 11,545 | −1.517 / 1,365 | −0.952 / 47 | **+0.043 / 0** |
| routed WNS | +0.009 | 未产生 | −2.567 | −1.288 | −0.597 | **+0.005** |
| routed setup 失败 | 0 | 未产生 | 27,474 | 5,579 | 247 | **0** |
| WHS | 0.000 | 未产生 | 0.000 | 0.000 | 0.000 | 0.000 |
| hold 失败 | 0 | 未产生 | 0 | 0 | 0 | 0 |
| Slice FF | 45,728 | 65,032 | 64,913 | 65,594 | 65,407 | 65,464 |

## 需要注意

`+0.005 ns` 的裕量很薄。本版只改 `v2/impl/*.tcl`，未触及 RTL，因此功能与周期与
`1722bbf` 完全相同，无需重跑 Phase P 回放；但也意味着裕量完全由物理实现决定，换
一次布线 seed、温度或电压档位后可能翻负。若需工程裕量，可对现有
`v2_buffered_registered_routed.dcp` 跑 post-route `phys_opt_design`
（`v2/impl/physopt_postroute.tcl`，已支持 report-only 模式），或对最差路径
（`mm_tile_ram_act` RAMB36E1 → `remaining_q`，4 级 LUT）加一级流水。

## 相关目录

- `../vivado_p8_c256_k768_5ns_row32_lane_1722bbf/` — 上一版布线（WNS −0.597，247 个
  失败端点全在 lane 12）
- `../phasep_row32_bg50_1722bbf/` — 同 RTL 的 50% 派生输入回放（本版未改动 RTL）
- `../vivado_p8_c256_k768_5ns_row32_shift_874716a/` — 移位控制寄存器化版本（−1.288）
- `../vivado_p8_c256_k768_5ns_row32_acc_33a986b/` — ACC 列布局首版（−2.567）
- `../vivado_p8_c256_k768_5ns_row32_ed08666/` — 加 ACC 约束前的失败记录（零布通）
- `../vivado_p8_c256_k768_5ns_physopt_fb080fe/` — scalar 排出通路，5 ns 已通过
