# VC709 P2/C16/K64 5 ns 布局布线原始报告

EN: Raw Vivado out-of-context implementation reports for the standalone core.
     Conclusions must be read from the `.rpt`/`.csv`/`.log` files here.
CN: 独立矩阵核在 VC709 上的 OOC 布局布线原始报告；结论以同目录原文为准。

## 运行条件

| 项 | 值 |
| --- | --- |
| 源码 | `feat/v2-minimal-sparse-gemm@77b90e9`（引入 3 MiB 共享缓冲之前） |
| 顶层 | `v2_gemm_core` |
| 参数 | `P=2 C=16 K_MAX=64` |
| 器件 / 速度等级 | `xc7vx690tffg1761-2` |
| 周期 / 不确定性 | 5.000 ns / 0.200 ns |
| 接口预算 | input/output max 1.000 ns，min 0.000 ns |
| 工具 | Vivado v2018.3 (lin64) build 2405991 |
| 主机 / 时间 | gpupro6000c，2026-11-23 20:40–20:42 |
| 命令 | `bash v2/scripts/run_route.sh build/v2-route-small 2 16 64 5.0` |

布线后 DCP 未提交，可按上表命令重跑生成。

## 原始文件

文件集合与 `vivado_p8_c256_k768_5ns/` 相同（`summary.csv`、`config.txt`、`core_ooc.xdc`、
`stage.txt`、`route_status.rpt`、各阶段 `*_util.rpt`/`*_timing.rpt`、`placed_congestion.rpt`、
`routed_*` 分组时序报告、`routed_hierarchy.rpt`、`routed_drc.rpt`、`routed_fanout.rpt`、
`vivado.log`）。该配置没有共享 loader，因此不含 `*_bram.csv`。

## 原文摘要（不作为结论替代）

`summary.csv` 的数值行：

```
2,16,64,5.000,37,2726,0,0.990,0.0,0,-0.761,-129.088,254,1.732,0
```

- `route_errors=0`，`route_status.rpt` 记录 2,726 个可布网络全部布通。
- setup WNS +0.990 ns（0 失败端点）；hold WHS −0.761 ns（254 个失败端点）；pulse width WPWS +1.732 ns（0 失败）。
- `routed_util.rpt`：Slice LUT 1,027、Slice Register 1,267、Block RAM Tile 1.5、DSP48E1 37。
- `routed_hold_input.rpt` 中最差路径为 `cfg_col`/`cfg_exp` 输入端口到
  `u_v2_result_drain/scales_reg*`（该指数表被推断为分布式 RAM）。

本次仅记录测量结果，未修改 RTL 或约束。
