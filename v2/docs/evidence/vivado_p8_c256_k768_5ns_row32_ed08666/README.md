# VC709 P8/C256/K768 5 ns 布局布线（row32，`ed08666`）—— route_design 失败

EN: Raw Vivado reports of the row32 registered run. Routing failed: the router
    aborted on congestion before routing any net. No `routed_*` report, no
    `summary.csv` and no checkpoint exist for this run; the files here are the
    unedited output up to and including the failure.
CN: row32 片内寄存器顶层的 Vivado 原始报告。布线失败——布局拥塞触发 `route_design`
    中止，一个网络都未布通。本次没有 `routed_*` 报告、`summary.csv` 或检查点；
    本目录保存到失败为止的原始输出。

## 结论先行

这是一次**失败记录**，不是时序验收结果。`route_design` 在 13 分 37 秒后报
`Design is not routable as its congestion level is 6` 并退出，`stage.txt` 停在
`route_design`。可布网络 165,424 条，`route_status.rpt` 记录的
`# of unrouted nets` 同为 165,424，即零布通。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@ed08666` |
| 顶层 | `v2_buffered_registered` |
| 参数 | `P=8 C=256 K_MAX=768 ROW_DRAIN_LANES=32 SHARED_WORDS=183552` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 时钟 | `sys_clk_p/n` 差分 5.000 ns，不确定性 0.200 ns（`vc709_registered.xdc`） |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-24 21:11–21:25 |
| 命令 | `bash v2/scripts/run_route.sh --buffered-registered --row32 build/v2r-row32 8 256 768 5.0` |

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `config.txt` | 工具版本、器件、顶层、参数、源码清单 |
| `vc709_registered.xdc` | 本次解析出的板级约束原文 |
| `stage.txt` | 流程最终阶段（`route_design`，未推进到报告阶段） |
| `route_status.rpt` | 可布与已布通网络计数 |
| `placed_congestion.rpt` | 布局后拥塞窗口、方向与各资源占比 |
| `opt_util.rpt`、`opt_timing.rpt` | opt_design 后资源与时序 |
| `placed_util.rpt`、`placed_timing.rpt` | 布局后资源与时序 |
| `physopt_util.rpt`、`physopt_timing.rpt` | phys_opt_design 后资源与时序 |
| `synth_bram.csv` | 整核与 `u_shared_loader` 的 RAMB36E1/RAMB18E1 计数 |
| `synth_hierarchy.rpt` | 综合后逐模块资源 |
| `vivado.log` | 完整工具日志（原文件，含拥塞细节与错误） |

本目录**没有** `summary.csv`、`routed_timing.rpt`、`routed_*` 分组报告和 DCP，因为
流程在布线阶段终止，这些文件从未生成。

## 原文摘要（不作为结论替代）

`vivado.log`：

```
ERROR: [Route 35-3] Design is not routable as its congestion level is 6.
Direction: North
Congested clusters found at Level 6
Effective congestion level: 7 Aspect Ratio: 0.5 Sparse Ratio: 0.5
Direction: South
Congested clusters found at Level 6
Effective congestion level: 7 Aspect Ratio: 0.5 Sparse Ratio: 0.5
Direction: East
Congested clusters found at Level 0
Effective congestion level: 2 Aspect Ratio: 0.555556 Sparse Ratio: 1.0625
Direction: West
Congested clusters found at Level 1
Effective congestion level: 3 Aspect Ratio: 0.8 Sparse Ratio: 0.5
INFO: [Route 35-17] Router encountered errors. Please check the log file for details
route_design failed
ERROR: [Common 17-39] 'route_design' failed due to earlier errors.
```

`route_status.rpt`：

```
# of logical nets ......... 222,848
# of routable nets ....... 165,424
# of unrouted nets ....... 165,424
# of nets with routing errors  0
```

`placed_congestion.rpt`（布局后，最高两处为 6 级）：

| 方向 | 级别 | 拥塞 | 窗口 | 主体单元 | RAMB | DSP |
| --- | ---: | ---: | --- | --- | ---: | ---: |
| North | 6 | 140% | `CLBLM_R_X45Y133` – `CLBLM_R_X109Y196` | `u_v2_pe_array` 77% | 90% | 100% |
| South | 6 | 142% | `NULL_X116Y355` – `CLBLM_L_X108Y404` | `u_v2_pe_array` 98% | 0% | 100% |
| East | 1 | 104% | `CLBLM_L_X100Y254` – `CLBLM_R_X101Y255` | `g_row_drain.u_row_drain` 69% | — | — |
| West | 1 | 100% | `CLBLM_R_X111Y231` – `CLBLM_L_X112Y232` | `u_v2_pe_array` 61% | — | — |

两个 6 级窗口都横跨约 60 个以上 CLB 行或列，说明未布通的网络被布局拉到了很长的
距离；North 窗口的 RAMB 90% / DSP 100% 表明窗口中几乎没有可用布线资源。

`physopt_util.rpt`：

| 资源 | 用量 | 占比 |
| --- | ---: | ---: |
| Slice LUTs | 42,211 | 9.74% |
| LUT as Logic | 39,967 | 9.23% |
| Slice Registers | 65,032 | 7.51% |
| Block RAM Tile | 749（705 RAMB36E1 + 88 RAMB18E1） | 50.95% |
| DSP48E1 | 2,388 | 66.33% |

`synth_bram.csv` 记录 `shared_loader` 占 632 个 RAMB36E1 + 88 个 RAMB18E1（等效 676）。

各阶段的**估算**时序（布线未完成，因此这是估计值而非收敛结论）：

| 阶段 | WNS | TNS | setup 失败 | WHS | THS | hold 失败 | WPWS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `opt_timing.rpt` | +0.733 | 0.000 | 0 | −0.254 | — | 113,118 | 1.732 |
| `placed_timing.rpt` | −1.262 | −5,216.684 | 10,730 | −0.402 | — | 18,757 | 1.732 |
| `physopt_timing.rpt` | −1.218 | −5,033.708 | 10,548 | −0.402 | — | 18,759 | 1.732 |

综合后（`opt_timing`）setup 尚有余量，但一旦布局，setup 掉到 −1.262 ns 并有
10,730 个失败端点，说明物理实现阶段才是 row32 的瓶颈，与前面的拥塞一致。

## 与 `fb080fe` 片内寄存器版本的对照

| 指标 | `fb080fe`（scalar 排出） | `ed08666`（row32 排出） |
| --- | ---: | ---: |
| 逻辑网络 | 190,502 | 222,848（+17.0%） |
| 可布网络 | 151,652 | 165,424（+9.1%） |
| Slice LUT（phys_opt 后） | 37,443 | 42,211（+12.7%） |
| Slice FF（phys_opt 后） | 45,728 | 65,032（+42.2%） |
| 布线结果 | 全通，WNS +0.009 / WHS 0.000 | **失败，零布通** |

`ed08666` 的时序结论尚未产生；本次失败说明 row32 排出通路在当前布局下无法布通，
需先解决拥塞（布线指令、布局约束或降低并行度）才能进入时序验收。

## 相关目录

- `../vivado_p8_c256_k768_5ns_registered_fb080fe/` — scalar 排出的片内寄存器布线（通过）
- `../vivado_p8_c256_k768_5ns_physopt_fb080fe/` — 在其检查点上的布线后物理优化（通过）
- `../phasep_row32_d6957a0/` — row32 的 Phase P 回放结果（功能与周期）
