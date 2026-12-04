# VC709 P8/C256/K768 5 ns 布局布线（`v2_buffered_gemm`，`fb080fe`）

EN: Raw Vivado out-of-context reports for the buffered top level after the
    registered handshake changes. Files are unedited tool output.
CN: 握手寄存改动后缓冲顶层的 OOC 布局布线原始报告，文件未经编辑。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@fb080fe` |
| 顶层 | `v2_buffered_gemm` |
| 参数 | `P=8 C=256 K_MAX=768 SHARED_WORDS=183552` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 周期 / 时钟不确定性 | 5.000 ns / 0.200 ns（setup 与 hold 共用） |
| 接口预算 | input/output max 1.000 ns，min 0.000 ns |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-24 03:08–03:25（975 s） |
| 命令 | `bash v2/scripts/run_route.sh --buffered build/v2f-tests/route-buffered 8 256 768 5.0` |

流程正常结束并写出 DCP（约 66 MiB，未提交）。`stage.txt` 为 `routed_timing_failed`：
hold 仍有违例时脚本保留全部报告并返回非零。

## 原始文件

| 文件 | 内容 |
| --- | --- |
| `summary.csv` | 单行全局结果 |
| `config.txt`、`core_ooc.xdc` | 实际工具版本、参数、源码清单与解析后的约束原文 |
| `stage.txt` | 流程最终阶段 |
| `synth_bram.csv`、`routed_bram.csv` | 整核与 `u_shared_loader` 的 RAMB36E1/RAMB18E1 数量 |
| `route_status.rpt` | 可布网络、完整布通与路由错误计数 |
| `opt_*`、`placed_*`、`physopt_*`、`routed_*` 的 `_util.rpt`/`_timing.rpt` | 各阶段资源与时序 |
| `placed_congestion.rpt` | 布局拥塞 |
| `routed_setup_{internal,input,output}.rpt` | 20 条最差 setup 路径分组 |
| `routed_hold_{internal,input,output}.rpt` | 20 条最差 hold 路径分组 |
| `routed_drc.rpt`、`routed_fanout.rpt`、`routed_hierarchy.rpt` | DRC、扇出、层级 |
| `vivado.log` | 完整工具日志（原文件） |

## 原文摘要（不作为结论替代）

```
8,256,768,5.000,2388,151387,0,0.014,0.0,0,-0.489,-337.55,1024,1.732,0
```

- `route_status.rpt`：151,387 个可布网络全部布通，0 错误。
- setup WNS **+0.014 ns**、TNS 0.000、0 个失败端点（上一版 `980bd0e` 为 −0.146 ns / 26 个）。
- hold WHS −0.489 ns、THS −337.550 ns、1,024 个失败端点。
- pulse width WPWS +1.732 ns、0 失败。
- `routed_hold_input.rpt` 首条：`k_last[0]` 直连
  `u_core/u_mm_tile_frontend/last_lane_q_reg[0]/D`，0 级逻辑、纯布线 0.510 ns，
  违例由 `set_clock_uncertainty 0.200` 与 `set_input_delay -min 0.000` 共同构成。
- 资源见 `routed_util.rpt` 与 `routed_bram.csv`：Block RAM Tile 749.5（705 RAMB36E1
  + 89 RAMB18E1），其中 `u_shared_loader` 632 + 88。

## 相关目录

- `../vivado_p8_c256_k768_5ns/` — `45a5fc9`（WNS −2.029 / WHS −0.544）
- `../vivado_p8_c256_k768_5ns_timing_fix/` — `980bd0e`（WNS −0.146 / WHS −0.489）
- `../vivado_p8_c256_k768_5ns_registered_fb080fe/` — 同一源码的板级寄存器顶层
