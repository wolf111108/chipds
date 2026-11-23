# VC709 P8/C256/K768 5 ns 布局布线原始报告

EN: Raw Vivado out-of-context implementation reports. This file only indexes them;
the `.rpt`/`.csv`/`.log` files are the unedited tool output.
CN: Vivado OOC 布局布线原始报告。本文件仅作索引，结论以同目录 `.rpt`、`.csv`、`.log` 原文为准。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@45a5fc9` |
| 顶层 | `v2_buffered_gemm` |
| 参数 | `P=8 C=256 K_MAX=768 SHARED_WORDS=183552` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 周期 / 不确定性 | 5.000 ns / 0.200 ns |
| 接口预算 | input/output max 1.000 ns，min 0.000 ns |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-24 00:04–00:22 |
| 命令 | `bash v2/scripts/run_route.sh --buffered build/v2-route-buffered` |

流程 synth → opt → place → phys_opt → route → routed reports 正常结束。
布线后 DCP（`v2_buffered_gemm_routed.dcp`，约 61 MiB）未提交，可按上表命令重跑生成。

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果：网络数、路由错误、WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `config.txt`、`core_ooc.xdc` | 实际工具版本、参数、源码清单与本次解析出的约束原文 |
| `stage.txt` | 流程最终阶段 |
| `synth_bram.csv`、`routed_bram.csv` | 整核与 `u_shared_loader` 的 RAMB36E1/RAMB18E1 数量及等效块数 |
| `route_status.rpt` | 可布网络、完整布通与实际路由错误计数 |
| `opt_util.rpt`、`opt_timing.rpt` | opt_design 后资源与时序 |
| `placed_util.rpt`、`placed_timing.rpt`、`placed_congestion.rpt` | 布局后资源、时序与拥塞 |
| `physopt_util.rpt`、`physopt_timing.rpt` | phys_opt_design 后资源与时序 |
| `routed_util.rpt`、`routed_hierarchy.rpt` | 布线后整核与子模块资源归属 |
| `routed_timing.rpt` | 布线后全局 setup/hold/pulse width 汇总 |
| `routed_setup_{internal,input,output}.rpt` | 前 20 条最差 setup 路径，按端点位置分组 |
| `routed_hold_{internal,input,output}.rpt` | 前 20 条最差 hold 路径，按端点位置分组 |
| `routed_drc.rpt`、`routed_fanout.rpt` | DRC 与高扇出网络 |
| `vivado.log` | 完整工具日志（原文件，含所有阶段时间与告警） |

## 原文摘要（不作为结论替代）

`summary.csv` 的数值行：

```
8,256,768,5.000,2388,131926,0,-2.029,-15585.1,21540,-0.544,-9166.063,17259,1.732,0
```

- `route_errors=0`，`route_status.rpt` 记录 131,926 个可布网络全部布通。
- setup WNS −2.029 ns（21,540 个失败端点），hold WHS −0.544 ns（17,259 个失败端点），pulse width WPWS +1.732 ns（0 失败）。
- `routed_util.rpt`：Slice LUT 33,617（7.76%）、Slice Register 36,069（4.16%）、Block RAM Tile 1,097.5（74.66%）、DSP48E1 2,388（66.33%）。
- `routed_bram.csv`：整核 1,097 个 RAMB36E1 + 1 个 RAMB18E1，其中 `u_shared_loader` 1,024 个 RAMB36E1。
- `routed_fanout.rpt`：`wr_word_addr[10]`、`wr_word_addr[11]` 扇出 1,034。

本次仅记录测量结果，未修改 RTL 或约束。
