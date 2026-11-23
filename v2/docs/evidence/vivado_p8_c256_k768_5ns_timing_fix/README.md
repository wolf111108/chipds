# VC709 P8/C256/K768 5 ns 布局布线原始报告（时序修复后）

EN: Raw Vivado out-of-context reports after the shared-BRAM and exponent-write
    pipelining change. Contents are unedited tool output; conclusions must be
    read from the `.rpt`/`.csv`/`.log` files in this directory.
CN: 共享 BRAM 与指数写流水化之后的 OOC 布局布线原始报告。文件未经编辑，
    结论以同目录 `.rpt`、`.csv`、`.log` 原文为准。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@980bd0e` |
| 顶层 | `v2_buffered_gemm` |
| 参数 | `P=8 C=256 K_MAX=768 SHARED_WORDS=183552` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 周期 / 时钟不确定性 | 5.000 ns / 0.200 ns（setup 与 hold 共用） |
| 接口预算 | input/output max 1.000 ns，min 0.000 ns |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-24 01:31–01:50（约 19 分钟） |
| 命令 | `bash v2/scripts/run_route.sh --buffered build/v2r-route-buffered` |

流程 synth → opt → place → phys_opt → route → routed reports 正常结束，布线后
DCP（`v2_buffered_gemm_routed.dcp`，约 65 MiB）未提交，可按上表命令重跑生成。

`stage.txt` 为 `routed_timing_failed`：脚本在边界端点仍有违例时保留全部报告并返回
非零，据此判定本次 200 MHz 验收未通过。

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果：DSP 数、网络数、路由错误、WNS/TNS/WHS/THS/WPWS 与失败端点数 |
| `config.txt`、`core_ooc.xdc` | 实际工具版本、参数、源码清单与本次解析出的约束原文 |
| `stage.txt` | 流程最终阶段 |
| `synth_bram.csv`、`routed_bram.csv` | 整核与 `u_shared_loader` 的 RAMB36E1/RAMB18E1 数量及等效块数 |
| `route_status.rpt` | 可布网络、完整布通与路由错误计数 |
| `opt_util.rpt`、`opt_timing.rpt` | opt_design 后资源与时序 |
| `placed_util.rpt`、`placed_timing.rpt`、`placed_congestion.rpt` | 布局后资源、时序与拥塞 |
| `physopt_util.rpt`、`physopt_timing.rpt` | phys_opt_design 后资源与时序 |
| `routed_util.rpt`、`routed_hierarchy.rpt` | 布线后整核与子模块资源归属 |
| `routed_timing.rpt` | 布线后全局 setup/hold/pulse width 汇总 |
| `routed_setup_{internal,input,output}.rpt` | 20 条最差 setup 路径，按端点位置分组 |
| `routed_hold_{internal,input,output}.rpt` | 20 条最差 hold 路径，按端点位置分组 |
| `routed_drc.rpt`、`routed_fanout.rpt` | DRC 与高扇出网络 |
| `vivado.log` | 完整工具日志（原文件） |

## 原文摘要（不作为结论替代）

`summary.csv` 的数值行：

```
8,256,768,5.000,2388,151454,0,-0.146,-1.94,26,-0.489,-332.976,1012,1.732,0
```

- `route_errors=0`；`route_status.rpt` 记录 151,454 个可布网络全部布通。
- setup WNS −0.146 ns、TNS −1.940 ns、26 个失败端点；
  hold WHS −0.489 ns、THS −332.976 ns、1,012 个失败端点；
  pulse width WPWS +1.732 ns、0 失败。
- `routed_util.rpt`：Slice LUT 37,332（8.62%）、Slice Register 45,484（5.25%）、
  Block RAM Tile 749.5（50.99%）、DSP48E1 2,388（66.33%）。
- `routed_bram.csv`：整核 705 个 RAMB36E1 + 89 个 RAMB18E1（等效 749.5 块），
  其中 `u_shared_loader` 632 + 88（等效 676 块）。
- `routed_setup_internal.rpt`、`routed_hold_internal.rpt` 的 20 条记录均为 `Slack (MET)`，
  最差内部 setup 为 +0.163 ns，最差内部 hold 为 +0.050 ns。
- 剩余违例全部落在 OOC 边界：`routed_setup_input.rpt` 首条为 `load_k_last[4]`
  经 9 级组合（含 4 个 CARRY4）到 `u_shared_loader/read_addr_q_reg[2]/CE`；
  `routed_hold_input.rpt` 首条为 `k_last[0]` 零逻辑级直连
  `u_core/u_mm_tile_frontend/last_lane_q_reg[0]/D`，违例由
  `set_clock_uncertainty 0.200` 与 `set_input_delay -min 0.000` 共同构成。

## 同一基线的对照

上一轮 `45a5fc9` 的同目录同级报告见 `../vivado_p8_c256_k768_5ns/`：
布线 131,926 个网络，WNS −2.029 ns / 21,540 个失败端点，WHS −0.544 ns / 17,259 个
失败端点，Block RAM Tile 1,097.5（74.66%）。
